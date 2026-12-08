const express = require('express');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, HttpError } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { can } = require('../../lib/permissions');
const { audit } = require('../../lib/audit');
const { toCsv } = require('../../lib/csv');
const { netPaid, outstanding, monthBounds, monthRe } = require('../../lib/finance');
const { summariseMonth } = require('../../lib/attendance');
const { getSettings } = require('../../lib/settings');

const r = express.Router();
const today = () => new Date().toISOString().slice(0, 10);
const LIMIT = 5000;
const col = (key, label) => ({ key, label });

/**
 * Each report names the module whose "view" it needs on top of reports:view, so the reports
 * screen can never reveal data the user could not open directly.
 */
const REPORTS = {
  clients: {
    title: 'Clients & pending payments', needs: ['clients', 'view'],
    columns: [col('code', 'Code'), col('name', 'Client'), col('status', 'Status'), col('videos_per_month', 'Videos / month'), col('package', 'Monthly package'), col('collected', 'Collected'), col('pending', 'Pending')],
    async build() {
      const rows = unwrap(await db().from('clients').select('client_code, business_name, status, videos_per_month, monthly_package_amount, collected_amount, pending_amount').order('business_name').limit(LIMIT));
      return rows.map((c) => ({ code: c.client_code, name: c.business_name, status: c.status, videos_per_month: c.videos_per_month, package: Number(c.monthly_package_amount), collected: Number(c.collected_amount), pending: Number(c.pending_amount) }));
    },
  },
  videos: {
    title: 'Video pipeline', needs: ['videos', 'view'], ranged: true,
    columns: [col('title', 'Video'), col('client', 'Client'), col('stage', 'Stage'), col('deadline', 'Editing deadline'), col('expected', 'Expected delivery'), col('delivered', 'Delivered on'), col('revisions', 'Revisions')],
    async build({ from, to }) {
      const rows = unwrap(await db().from('videos').select('title, stage, editing_deadline, expected_delivery_date, delivery_date, revision_count, client:clients(business_name)').gte('created_at', `${from}T00:00:00Z`).lte('created_at', `${to}T23:59:59Z`).order('created_at', { ascending: false }).limit(LIMIT));
      return rows.map((v) => ({ title: v.title, client: v.client?.business_name, stage: v.stage, deadline: v.editing_deadline, expected: v.expected_delivery_date, delivered: v.delivery_date, revisions: v.revision_count }));
    },
  },
  delayed: {
    title: 'Delayed deliveries', needs: ['delivery', 'view'],
    columns: [col('title', 'Video'), col('client', 'Client'), col('stage', 'Stage'), col('expected', 'Expected delivery'), col('days_late', 'Days late')],
    async build() {
      const rows = unwrap(await db().from('videos').select('title, stage, expected_delivery_date, client:clients(business_name)').neq('stage', 'delivered').lt('expected_delivery_date', today()).order('expected_delivery_date').limit(LIMIT));
      return rows.map((v) => ({ title: v.title, client: v.client?.business_name, stage: v.stage, expected: v.expected_delivery_date, days_late: Math.floor((Date.parse(today()) - Date.parse(v.expected_delivery_date)) / 86400000) }));
    },
  },
  income: {
    title: 'Income & expenses ledger', needs: ['accounts', 'view'], ranged: true,
    columns: [col('date', 'Date'), col('type', 'Type'), col('description', 'Description'), col('method', 'Method'), col('reference', 'Reference'), col('amount', 'Amount')],
    async build({ from, to }) {
      const rows = unwrap(await db().from('financial_transactions').select('txn_date, direction, description, method, transaction_ref, amount').gte('txn_date', from).lte('txn_date', to).order('txn_date', { ascending: false }).limit(LIMIT));
      return rows.map((t) => ({ date: t.txn_date, type: t.direction === 'credit' ? 'Income' : 'Expense', description: t.description, method: t.method, reference: t.transaction_ref, amount: Number(t.amount) }));
    },
  },
  receivables: {
    title: 'Outstanding invoices', needs: ['accounts', 'view'],
    columns: [col('number', 'Invoice'), col('client', 'Client'), col('status', 'Status'), col('due', 'Due date'), col('total', 'Total'), col('paid', 'Paid'), col('balance', 'Balance')],
    async build() {
      const rows = unwrap(await db().from('invoices').select('invoice_number, status, due_date, total_amount, client:clients(business_name), payments:client_payments(amount, kind)').neq('status', 'cancelled').order('due_date').limit(LIMIT));
      return rows.map((i) => { const paid = netPaid(i.payments); return { number: i.invoice_number, client: i.client?.business_name, status: i.status, due: i.due_date, total: Number(i.total_amount), paid, balance: outstanding(i.total_amount, paid) }; }).filter((x) => x.balance > 0);
    },
  },
  attendance: {
    title: 'Monthly attendance', needs: ['attendance_team', 'view'], monthly: true,
    columns: [col('name', 'Employee'), col('present', 'Days present'), col('leave', 'Leave days'), col('late', 'Late days'), col('early', 'Early exits'), col('worked', 'Hours worked'), col('overtime_hours', 'Overtime hours'), col('overtime_amount', 'Overtime ₹'), col('permission_hours', 'Permission hours')],
    async build({ month }) {
      const { from, to } = monthBounds(month);
      const cfg = await getSettings('attendance');
      const emps = unwrap(await db().from('employees').select('id, full_name').not('employment_status', 'in', '(resigned,terminated)').order('full_name'));
      const ids = emps.map((e) => e.id);
      if (!ids.length) return [];
      const [a, l, p] = await Promise.all([
        db().from('attendance').select('employee_id, check_in, worked_minutes, late_minutes, early_leave_minutes, overtime_minutes').in('employee_id', ids).gte('work_date', from).lte('work_date', to),
        db().from('leave_requests').select('employee_id').in('employee_id', ids).eq('status', 'approved').gte('leave_date', from).lte('leave_date', to),
        db().from('permission_requests').select('employee_id, hours').in('employee_id', ids).eq('status', 'approved').gte('request_date', from).lte('request_date', to),
      ]);
      const [A, L, P] = [unwrap(a), unwrap(l), unwrap(p)];
      return emps.map((e) => {
        const s = summariseMonth({ rows: A.filter((x) => x.employee_id === e.id), rate: cfg.overtime_rate_per_hour, leaveDays: L.filter((x) => x.employee_id === e.id).length, permissionHours: P.filter((x) => x.employee_id === e.id).reduce((t, x) => t + Number(x.hours), 0) });
        return { name: e.full_name, present: s.days_present, leave: s.leave_days, late: s.late_days, early: s.early_leave_days, worked: Math.round((s.worked_minutes / 60) * 100) / 100, overtime_hours: Math.round((s.overtime_minutes / 60) * 100) / 100, overtime_amount: s.overtime_amount, permission_hours: s.permission_hours };
      });
    },
  },
  payroll: {
    title: 'Payroll register', needs: ['payroll', 'view'], monthly: true,
    columns: [col('name', 'Employee'), col('basic', 'Basic'), col('overtime', 'Overtime'), col('deductions', 'Deductions'), col('net', 'Net payable'), col('status', 'Status'), col('paid_on', 'Paid on')],
    async build({ month }) {
      const rows = unwrap(await db().from('salary_payments').select('basic_salary, overtime_amount, deductions_total, net_payable, status, paid_on, employee:employees!inner(full_name)').eq('month', `${month}-01`).order('created_at').limit(LIMIT));
      return rows.map((p) => ({ name: p.employee.full_name, basic: Number(p.basic_salary), overtime: Number(p.overtime_amount), deductions: Number(p.deductions_total), net: Number(p.net_payable), status: p.status, paid_on: p.paid_on }));
    },
  },
  equipment: {
    title: 'Equipment register', needs: ['equipment', 'view'],
    columns: [col('code', 'Code'), col('name', 'Name'), col('category', 'Category'), col('status', 'Status'), col('condition', 'Condition'), col('price', 'Purchase price'), col('holder', 'Issued to'), col('due', 'Return due')],
    async build() {
      const rows = unwrap(await db().from('equipment').select('equipment_code, name, category, status, condition, purchase_price, assignments:equipment_assignments(team, expected_return_date, actual_return_date, employee:employees(full_name))').order('equipment_code').limit(LIMIT));
      return rows.map((e) => { const open = e.assignments.find((a) => !a.actual_return_date); return { code: e.equipment_code, name: e.name, category: e.category, status: e.status, condition: e.condition, price: e.purchase_price === null ? null : Number(e.purchase_price), holder: open ? open.employee?.full_name ?? open.team : null, due: open?.expected_return_date ?? null }; });
    },
  },
};

r.get('/', requirePerm('reports', 'view'), (req, res) => {
  res.json(Object.entries(REPORTS).filter(([, d]) => can(req.auth.perms, d.needs[0], d.needs[1])).map(([key, d]) => ({ key, title: d.title, ranged: !!d.ranged, monthly: !!d.monthly })));
});

r.get('/:key', requirePerm('reports', 'view'), asyncHandler(async (req, res) => {
  const def = REPORTS[req.params.key];
  if (!def) throw new HttpError(404, 'Unknown report');
  if (!can(req.auth.perms, def.needs[0], def.needs[1])) throw new HttpError(403, 'You do not have access to the data in this report');
  const d30 = new Date(Date.now() - 30 * 86400000).toISOString().slice(0, 10);
  const from = /^\d{4}-\d{2}-\d{2}$/.test(req.query.from || '') ? req.query.from : d30;
  const to = /^\d{4}-\d{2}-\d{2}$/.test(req.query.to || '') ? req.query.to : today();
  if (from > to) throw new HttpError(400, 'The start date is after the end date');
  const month = monthRe.test(req.query.month || '') ? req.query.month : today().slice(0, 7);
  const rows = await def.build({ from, to, month });
  if (req.query.format === 'csv') {
    if (!can(req.auth.perms, 'reports', 'export')) throw new HttpError(403, 'You do not have permission to export reports');
    await audit(req, { action: 'export', entity: 'report', entityId: req.params.key, after: { rows: rows.length } });
    // Returned inside JSON so the app can copy or save it; the export itself is audited above.
    return res.json({ filename: `${req.params.key}-${today()}.csv`, csv: toCsv(def.columns, rows), rows: rows.length });
  }
  res.json({ key: req.params.key, title: def.title, columns: def.columns, rows, truncated: rows.length >= LIMIT });
}));

module.exports = r;
