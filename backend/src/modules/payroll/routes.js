const express = require('express');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams, HttpError } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { validate } = require('../../middleware/validate');
const { audit } = require('../../lib/audit');
const { notifyEmployees } = require('../../lib/notify');
const { computePayslip, monthBounds, monthRe, salaryOn, METHODS } = require('../../lib/finance');
const { resolveFunding } = require('../../lib/ledger');

const r = express.Router();
const today = () => new Date().toISOString().slice(0, 10);
const monthParam = (req) => {
  const m = req.query.month || req.body?.month;
  if (!monthRe.test(m || '')) throw new HttpError(400, 'Month must look like 2026-06');
  return m;
};

/** Everything payroll needs for one month, gathered in four queries (not one per employee). */
async function gather(month, employeeIds) {
  const b = monthBounds(month);
  let eq = db().from('employees').select('id, full_name, employee_code, date_of_joining, department:departments(name)').not('employment_status', 'in', '(resigned,terminated,inactive)').order('full_name');
  if (employeeIds) eq = eq.in('id', employeeIds);
  const employees = unwrap(await eq).filter((e) => !e.date_of_joining || e.date_of_joining <= b.to);
  const ids = employees.map((e) => e.id);
  if (!ids.length) return { b, rows: [] };
  const [sal, ot, ded, pay] = await Promise.all([
    db().from('employee_salary').select('employee_id, basic_salary, effective_from').in('employee_id', ids),
    db().from('overtime_records').select('employee_id, amount').in('employee_id', ids).gte('work_date', b.from).lte('work_date', b.to),
    db().from('salary_deductions').select('employee_id, amount').in('employee_id', ids).eq('month', b.from),
    db().from('salary_payments').select('*').in('employee_id', ids).eq('month', b.from),
  ]);
  const [S, O, D, P] = [unwrap(sal), unwrap(ot), unwrap(ded), unwrap(pay)];
  const rows = employees.map((e) => {
    const s = salaryOn(S.filter((x) => x.employee_id === e.id), b.to);
    const overtime = O.filter((x) => x.employee_id === e.id).reduce((a, x) => a + Number(x.amount), 0);
    const deductions = D.filter((x) => x.employee_id === e.id).reduce((a, x) => a + Number(x.amount), 0);
    return { employee: { id: e.id, full_name: e.full_name, employee_code: e.employee_code, department: e.department?.name ?? null }, missing_salary: !s, ...computePayslip({ basic: s ? s.basic_salary : 0, overtime, deductions }), payment: P.find((x) => x.employee_id === e.id) || null };
  });
  return { b, rows };
}

r.get('/preview', requirePerm('payroll', 'view'), asyncHandler(async (req, res) => {
  const month = monthParam(req);
  const { rows } = await gather(month);
  const payable = rows.filter((x) => !x.payment || x.payment.status !== 'paid');
  res.json({
    month, items: rows,
    totals: {
      employees: rows.length,
      net_payable: Math.round(rows.reduce((s, x) => s + (x.payment?.status === 'paid' ? Number(x.payment.net_payable) : x.net_payable), 0) * 100) / 100,
      overtime: Math.round(rows.reduce((s, x) => s + x.overtime_amount, 0) * 100) / 100,
      deductions: Math.round(rows.reduce((s, x) => s + x.deductions_total, 0) * 100) / 100,
      paid: rows.filter((x) => x.payment?.status === 'paid').length,
      pending: payable.length,
      missing_salary: rows.filter((x) => x.missing_salary).length,
    },
  });
}));

// Create or refresh pending payslips. Paid ones are never touched.
r.post('/generate', requirePerm('payroll', 'create'), validate(z.object({ month: z.string().regex(monthRe) })), asyncHandler(async (req, res) => {
  const { month } = req.body;
  if (month > today().slice(0, 7)) throw new HttpError(400, 'Payroll cannot be generated for a future month');
  const { b, rows } = await gather(month);
  const todo = rows.filter((x) => !x.missing_salary && x.payment?.status !== 'paid');
  if (todo.length) {
    unwrap(await db().from('salary_payments').upsert(todo.map((x) => ({
      employee_id: x.employee.id, month: b.from, basic_salary: x.basic_salary, overtime_amount: x.overtime_amount,
      deductions_total: x.deductions_total, net_payable: x.net_payable, status: 'pending',
    })), { onConflict: 'employee_id,month' }));
  }
  await audit(req, { action: 'generate', entity: 'payroll', entityId: month, after: { generated: todo.length, skipped_no_salary: rows.filter((x) => x.missing_salary).length } });
  res.json({ month, generated: todo.length, skipped_no_salary: rows.filter((x) => x.missing_salary).length, already_paid: rows.filter((x) => x.payment?.status === 'paid').length });
}));

r.get('/', requirePerm('payroll', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('salary_payments').select('*, employee:employees!inner(id, full_name, employee_code)', { count: 'exact' });
  if (monthRe.test(req.query.month || '')) q = q.eq('month', `${req.query.month}-01`);
  if (['pending', 'paid'].includes(req.query.status)) q = q.eq('status', req.query.status);
  const { data, error, count } = await q.order('month', { ascending: false }).range(from, to);
  res.json({ items: unwrap({ data, error }), total: count ?? 0, page, pageSize });
}));

const paySchema = z.object({ paid_on: z.string().date().optional(), transfer_ref: z.string().trim().max(80).optional().nullable(), method: z.enum(METHODS).default('bank_transfer'), bank_account_id: z.string().uuid().optional().nullable() });

r.patch('/:id/pay', requirePerm('payroll', 'approve'), validate(paySchema), asyncHandler(async (req, res) => {
  const row = unwrap(await db().from('salary_payments').select('*, employee:employees(id, full_name)').eq('id', req.params.id).maybeSingle(), 'Payslip not found');
  if (row.status === 'paid') throw new HttpError(409, 'This payslip is already paid');
  // Recompute so late overtime or deductions are not missed.
  const month = row.month.slice(0, 7);
  const { rows } = await gather(month, [row.employee_id]);
  const fresh = rows[0];
  if (!fresh || fresh.missing_salary) throw new HttpError(409, 'No salary is set for this employee');
  const paidOn = req.body.paid_on || today();
  // Salary leaves the company: cash needs no bank, anything else must name the account, and the source must cover it.
  const fundingBank = Number(fresh.net_payable) > 0 ? await resolveFunding({ method: req.body.method, bank_account_id: req.body.bank_account_id, amount: fresh.net_payable, outflow: true }) : null;
  const updated = unwrap(await db().from('salary_payments').update({
    basic_salary: fresh.basic_salary, overtime_amount: fresh.overtime_amount, deductions_total: fresh.deductions_total, net_payable: fresh.net_payable,
    status: 'paid', paid_on: paidOn, transfer_ref: req.body.transfer_ref ?? null,
  }).eq('id', row.id).eq('status', 'pending').select('*').single());
  if (Number(updated.net_payable) > 0) {
    unwrap(await db().from('financial_transactions').insert({
      txn_date: paidOn, description: `Salary · ${row.employee.full_name} · ${month}`, party_type: 'employee', party_id: row.employee_id, direction: 'debit',
      amount: updated.net_payable, method: req.body.method, transaction_ref: req.body.transfer_ref ?? null, bank_account_id: fundingBank, created_by: req.auth.userId,
    }));
  }
  await notifyEmployees([row.employee_id], { kind: 'payroll', title: 'Salary paid', body: `Your ${month} salary has been paid.`, link: '/payslips' });
  await audit(req, { action: 'pay', entity: 'salary_payment', entityId: row.id, before: { net_payable: row.net_payable }, after: { net_payable: updated.net_payable, paid_on: paidOn } });
  res.json(updated);
}));

// ───────────── Deductions ─────────────
r.get('/deductions', requirePerm('payroll', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('salary_deductions').select('*, employee:employees!inner(id, full_name, employee_code)', { count: 'exact' });
  if (monthRe.test(req.query.month || '')) q = q.eq('month', `${req.query.month}-01`);
  if (req.query.employee_id) q = q.eq('employee_id', req.query.employee_id);
  const { data, error, count } = await q.order('created_at', { ascending: false }).range(from, to);
  res.json({ items: unwrap({ data, error }), total: count ?? 0, page, pageSize });
}));

async function assertMonthOpen(employeeId, monthStart) {
  const p = unwrap(await db().from('salary_payments').select('status').eq('employee_id', employeeId).eq('month', monthStart).maybeSingle());
  if (p?.status === 'paid') throw new HttpError(409, 'This month is already paid. Add the deduction to next month instead.');
}

const dedSchema = z.object({
  employee_id: z.string().uuid(),
  month: z.string().regex(monthRe),
  kind: z.enum(['advance', 'leave', 'other']),
  amount: z.number().positive().max(1e8),
  reason: z.string().trim().min(3).max(300),
});

r.post('/deductions', requirePerm('payroll', 'create'), validate(dedSchema), asyncHandler(async (req, res) => {
  const monthStart = `${req.body.month}-01`;
  await assertMonthOpen(req.body.employee_id, monthStart);
  const row = unwrap(await db().from('salary_deductions').insert({ employee_id: req.body.employee_id, month: monthStart, kind: req.body.kind, amount: req.body.amount, reason: req.body.reason, approved_by: req.auth.userId }).select('*').single());
  await notifyEmployees([req.body.employee_id], { kind: 'payroll', title: 'Salary deduction recorded', body: `${req.body.kind} · ${req.body.reason}`, link: '/payslips' });
  await audit(req, { action: 'create', entity: 'salary_deduction', entityId: row.id, after: { employee_id: row.employee_id, amount: row.amount, kind: row.kind } });
  res.status(201).json(row);
}));

r.delete('/deductions/:id', requirePerm('payroll', 'delete'), asyncHandler(async (req, res) => {
  const row = unwrap(await db().from('salary_deductions').select('*').eq('id', req.params.id).maybeSingle(), 'Deduction not found');
  await assertMonthOpen(row.employee_id, row.month);
  unwrap(await db().from('salary_deductions').delete().eq('id', row.id));
  await audit(req, { action: 'delete', entity: 'salary_deduction', entityId: row.id, before: { employee_id: row.employee_id, amount: row.amount, kind: row.kind, reason: row.reason } });
  res.status(204).end();
}));

// ───────────── Own payslips (any employee, own data only) ─────────────
r.get('/mine', requirePerm('payslips', 'view'), asyncHandler(async (req, res) => {
  const rows = unwrap(await db().from('salary_payments').select('*').eq('employee_id', req.auth.employee.id).eq('status', 'paid').order('month', { ascending: false }).limit(36));
  res.json(rows);
}));

module.exports = r;
