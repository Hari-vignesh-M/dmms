const express = require('express');
const { db } = require('../../lib/supabase');
const { asyncHandler } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { can } = require('../../lib/permissions');
const { summariseEquipment } = require('../../lib/equipment');
const { netPaid, outstanding, monthBounds } = require('../../lib/finance');

const r = express.Router();
const count = async (table, apply) => {
  let q = db().from(table).select('id', { count: 'exact', head: true });
  if (apply) q = apply(q);
  const { count: c } = await q;
  return c ?? 0;
};

// Only counts the user is allowed to see are returned; later phases add more KPIs here.
r.get('/summary', requirePerm('dashboard', 'view'), asyncHandler(async (req, res) => {
  const p = req.auth.perms;
  const monthStart = new Date(new Date().getFullYear(), new Date().getMonth(), 1).toISOString();
  const out = {};
  const jobs = [];
  if (can(p, 'employees', 'view')) {
    jobs.push(count('employees', (q) => q.eq('employment_status', 'active')).then((v) => { out.activeEmployees = v; }));
    jobs.push(count('employees').then((v) => { out.totalEmployees = v; }));
    const byDept = db().from('employees').select('department:departments(name)').eq('employment_status', 'active')
      .then(({ data }) => {
        const m = {};
        (data || []).forEach((e) => { const n = e.department?.name || 'Unassigned'; m[n] = (m[n] || 0) + 1; });
        out.employeesByDepartment = Object.entries(m).map(([name, value]) => ({ name, value }));
      });
    jobs.push(byDept);
  }
  if (can(p, 'departments', 'view')) jobs.push(count('departments', (q) => q.eq('is_active', true)).then((v) => { out.departments = v; }));
  if (can(p, 'clients', 'view')) {
    jobs.push(count('clients', (q) => q.eq('status', 'active')).then((v) => { out.activeClients = v; }));
    jobs.push(count('clients', (q) => q.gte('created_at', monthStart)).then((v) => { out.newClientsThisMonth = v; }));
    jobs.push(db().from('clients').select('status').then(({ data }) => {
      const m = {};
      (data || []).forEach((c) => { m[c.status] = (m[c.status] || 0) + 1; });
      out.clientsByStatus = Object.entries(m).map(([name, value]) => ({ name, value }));
    }));
  }
  if (can(p, 'videos', 'view')) {
    jobs.push(db().from('videos').select('stage').then(({ data }) => {
      const v = data || [];
      const done = v.filter((x) => ['approved', 'delivered'].includes(x.stage)).length;
      out.videosPlanned = v.length;
      out.videosCompleted = done;
      out.videosPending = v.length - done;
      out.pendingDeliveries = v.filter((x) => x.stage !== 'delivered').length;
      const m = {};
      v.forEach((x) => { m[x.stage] = (m[x.stage] || 0) + 1; });
      out.videosByStage = Object.entries(m).map(([name, value]) => ({ name, value }));
    }));
  }
  if (can(p, 'projects', 'view')) jobs.push(count('client_projects', (q) => q.eq('status', 'active')).then((v) => { out.projectsInProgress = v; }));
  if (can(p, 'attendance_team', 'view')) {
    const day = new Date(Date.now() + 330 * 60000).toISOString().slice(0, 10); // IST calendar day
    jobs.push(db().from('attendance').select('status, check_in').eq('work_date', day).then(({ data }) => {
      const rows = data || [];
      out.attendanceToday = rows.filter((x) => x.check_in).length;
      out.onLeaveToday = rows.filter((x) => x.status === 'leave').length;
    }));
  }
  if (can(p, 'equipment', 'view')) {
    jobs.push(db().from('equipment').select('status, assignments:equipment_assignments(actual_return_date, expected_return_date)').then(({ data }) => {
      const s = summariseEquipment(data || [], new Date().toISOString().slice(0, 10));
      out.equipmentAvailable = s.available;
      out.equipmentAssigned = s.assigned;
      out.equipmentIssues = s.damaged + s.under_maintenance + s.lost;
      out.equipmentOverdue = s.overdue_returns;
    }));
  }
  if (can(p, 'accounts', 'view')) {
    const month = new Date().toISOString().slice(0, 7);
    const b = monthBounds(month);
    jobs.push(db().from('financial_transactions').select('direction, amount').gte('txn_date', b.from).lte('txn_date', b.to).then(({ data }) => {
      const rows = data || [];
      out.revenueThisMonth = rows.filter((t) => t.direction === 'credit').reduce((s, t) => s + Number(t.amount), 0);
      out.expensesThisMonth = rows.filter((t) => t.direction === 'debit').reduce((s, t) => s + Number(t.amount), 0);
    }));
    jobs.push(db().from('invoices').select('total_amount, status, due_date, payments:client_payments(amount, kind)').in('status', ['pending', 'partial', 'overdue']).then(({ data }) => {
      const open = (data || []).map((i) => ({ ...i, balance: outstanding(i.total_amount, netPaid(i.payments)) })).filter((i) => i.balance > 0);
      const t = new Date().toISOString().slice(0, 10);
      out.outstandingPayments = open.reduce((s, i) => s + i.balance, 0);
      out.overdueInvoices = open.filter((i) => i.status === 'overdue' || (i.due_date && i.due_date < t)).length;
    }));
  }
  if (can(p, 'payroll', 'view')) {
    jobs.push(count('salary_payments', (q) => q.eq('status', 'pending')).then((v) => { out.payrollPending = v; }));
  }
  if (can(p, 'videos', 'view')) {
    const t = new Date().toISOString().slice(0, 10);
    jobs.push(count('videos', (q) => q.neq('stage', 'delivered').lt('expected_delivery_date', t)).then((v) => { out.delayedVideos = v; }));
  }
  await Promise.all(jobs);
  res.json(out);
}));

module.exports = r;
