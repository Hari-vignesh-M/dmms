const express = require('express');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams, HttpError } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { validate } = require('../../middleware/validate');
const { audit } = require('../../lib/audit');
const { can } = require('../../lib/permissions');
const { notifyEmployees } = require('../../lib/notify');
const { getSettings } = require('../../lib/settings');
const { evaluatePermission, deductionAmount, canDecide, localDate } = require('../../lib/attendance');

const r = express.Router();
const SELECT = '*, employee:employees!inner(id, full_name, employee_code, reporting_manager_id)';
const monthRe = /^\d{4}-(0[1-9]|1[0-2])$/;
const seesTeam = (req) => can(req.auth.perms, 'attendance_team', 'view');

const addDays = (d, n) => new Date(new Date(d).getTime() + n * 86400000).toISOString().slice(0, 10);

function monthBounds(month) {
  const [y, m] = month.split('-').map(Number);
  return { from: `${month}-01`, to: new Date(Date.UTC(y, m, 0)).toISOString().slice(0, 10) };
}

async function superAdminEmployeeIds() {
  const rows = unwrap(await db().from('employees').select('id, role:roles!inner(is_super_admin)').eq('role.is_super_admin', true));
  return rows.map((x) => x.id);
}

async function notifyApprovers(req, title, body, link) {
  const ids = [req.auth.employee.reporting_manager_id, ...(await superAdminEmployeeIds())].filter((id) => id && id !== req.auth.employee.id);
  await notifyEmployees(ids, { kind: 'leave_request', title, body, link });
}

function assertDateWindow(dateStr, attCfgOffset) {
  const today = localDate(new Date(), attCfgOffset);
  if (dateStr < addDays(today, -7)) throw new HttpError(400, 'Requests can only be made for the last 7 days or later');
  if (dateStr > addDays(today, 180)) throw new HttpError(400, 'That date is too far ahead');
}

function listHandler(table, dateCol) {
  return asyncHandler(async (req, res) => {
    const { page, pageSize, from, to } = pageParams(req.query);
    let q = db().from(table).select(SELECT, { count: 'exact' });
    if (!seesTeam(req)) q = q.eq('employee_id', req.auth.employee.id);
    else if (req.query.employee_id) q = q.eq('employee_id', req.query.employee_id);
    if (req.query.status) q = q.eq('status', req.query.status);
    if (monthRe.test(req.query.month || '')) { const b = monthBounds(req.query.month); q = q.gte(dateCol, b.from).lte(dateCol, b.to); }
    const { data, error, count } = await q.order(dateCol, { ascending: false }).range(from, to);
    res.json({ items: unwrap({ data, error }), total: count ?? 0, page, pageSize });
  });
}

async function loadForDecision(req, table) {
  const row = unwrap(await db().from(table).select(SELECT).eq('id', req.params.id).maybeSingle(), 'Request not found');
  if (row.status !== 'pending') throw new HttpError(409, `This request is already ${row.status}`);
  const ok = canDecide({
    approverPerms: can(req.auth.perms, 'leave', 'approve'),
    approverEmployeeId: req.auth.employee.id,
    approverIsSuper: req.auth.perms === '*',
    requesterEmployeeId: row.employee_id,
    requesterManagerId: row.employee.reporting_manager_id,
    canSeeTeam: seesTeam(req),
  });
  if (!ok) throw new HttpError(403, row.employee_id === req.auth.employee.id ? 'You cannot approve your own request' : 'Only the reporting manager or an authorised approver can decide this request');
  return row;
}

const decisionSchema = z.object({ decision: z.enum(['approve', 'reject']), note: z.string().trim().max(300).optional() });

// ───────────── Casual leave ─────────────
const leaveSchema = z.object({ leave_date: z.string().date(), reason: z.string().trim().min(3).max(300) });

r.get('/leaves', requirePerm('leave', 'view'), listHandler('leave_requests', 'leave_date'));

r.post('/leaves', requirePerm('leave', 'create'), validate(leaveSchema), asyncHandler(async (req, res) => {
  const att = await getSettings('attendance');
  assertDateWindow(req.body.leave_date, att.utc_offset_minutes);
  const dup = unwrap(await db().from('leave_requests').select('id').eq('employee_id', req.auth.employee.id).eq('leave_date', req.body.leave_date).in('status', ['pending', 'approved']).maybeSingle());
  if (dup) throw new HttpError(409, 'You already have a leave request for that day');
  const row = unwrap(await db().from('leave_requests').insert({ ...req.body, employee_id: req.auth.employee.id, leave_type: 'casual' }).select(SELECT).single());
  await notifyApprovers(req, 'Leave request', `${req.auth.employee.full_name} requested leave on ${row.leave_date}`, '/leave');
  await audit(req, { action: 'create', entity: 'leave_request', entityId: row.id, after: row });
  res.status(201).json(row);
}));

r.patch('/leaves/:id/decision', requirePerm('leave', 'approve'), validate(decisionSchema), asyncHandler(async (req, res) => {
  const row = await loadForDecision(req, 'leave_requests');
  const approve = req.body.decision === 'approve';
  const updated = unwrap(await db().from('leave_requests').update({ status: approve ? 'approved' : 'rejected', decided_by: req.auth.userId, decided_at: new Date().toISOString(), decision_note: req.body.note ?? null }).eq('id', row.id).select(SELECT).single());
  if (approve) {
    const existing = unwrap(await db().from('attendance').select('id, check_in').eq('employee_id', row.employee_id).eq('work_date', row.leave_date).maybeSingle());
    if (!existing) unwrap(await db().from('attendance').insert({ employee_id: row.employee_id, work_date: row.leave_date, status: 'leave' }));
    else if (!existing.check_in) unwrap(await db().from('attendance').update({ status: 'leave' }).eq('id', existing.id));
  }
  await notifyEmployees([row.employee_id], { kind: 'leave_decision', title: `Leave ${approve ? 'approved' : 'rejected'}`, body: `${row.leave_date}${req.body.note ? ` — ${req.body.note}` : ''}`, link: '/leave' });
  await audit(req, { action: approve ? 'approve' : 'reject', entity: 'leave_request', entityId: row.id, before: { status: 'pending' }, after: { status: updated.status, note: req.body.note } });
  res.json(updated);
}));

r.patch('/leaves/:id/cancel', requirePerm('leave', 'create'), asyncHandler(async (req, res) => {
  const row = unwrap(await db().from('leave_requests').select('*').eq('id', req.params.id).eq('employee_id', req.auth.employee.id).maybeSingle(), 'Request not found');
  if (row.status !== 'pending') throw new HttpError(409, 'Only pending requests can be cancelled');
  const updated = unwrap(await db().from('leave_requests').update({ status: 'cancelled' }).eq('id', row.id).select().single());
  await audit(req, { action: 'cancel', entity: 'leave_request', entityId: row.id });
  res.json(updated);
}));

// ───────────── Hourly permission ─────────────
const permSchema = z.object({ request_date: z.string().date(), hours: z.number().min(0.5).max(8), reason: z.string().trim().min(3).max(300) });

async function usedHours(employeeId, month, excludeId) {
  const b = monthBounds(month);
  let q = db().from('permission_requests').select('hours').eq('employee_id', employeeId).eq('status', 'approved').gte('request_date', b.from).lte('request_date', b.to);
  if (excludeId) q = q.neq('id', excludeId);
  return unwrap(await q).reduce((s, x) => s + Number(x.hours), 0);
}

r.get('/permissions', requirePerm('leave', 'view'), listHandler('permission_requests', 'request_date'));

// Monthly allowance and how much is used.
r.get('/permissions/usage', requirePerm('leave', 'view'), asyncHandler(async (req, res) => {
  const month = monthRe.test(req.query.month || '') ? req.query.month : new Date().toISOString().slice(0, 7);
  const emp = seesTeam(req) && req.query.employee_id ? req.query.employee_id : req.auth.employee.id;
  const cfg = await getSettings('leave');
  const used = await usedHours(emp, month);
  res.json({ month, used_hours: used, allowance_hours: cfg.monthly_permission_hours, remaining_hours: Math.max(0, cfg.monthly_permission_hours - used), max_hours_per_request: cfg.permission_hours_per_request });
}));

r.post('/permissions', requirePerm('leave', 'create'), validate(permSchema), asyncHandler(async (req, res) => {
  const [leaveCfg, att] = await Promise.all([getSettings('leave'), getSettings('attendance')]);
  if (req.body.hours > leaveCfg.permission_hours_per_request) throw new HttpError(400, `A permission request can be at most ${leaveCfg.permission_hours_per_request} hour(s)`);
  assertDateWindow(req.body.request_date, att.utc_offset_minutes);
  const row = unwrap(await db().from('permission_requests').insert({ ...req.body, employee_id: req.auth.employee.id }).select(SELECT).single());
  await notifyApprovers(req, 'Permission request', `${req.auth.employee.full_name} requested ${row.hours}h permission on ${row.request_date}`, '/leave');
  await audit(req, { action: 'create', entity: 'permission_request', entityId: row.id, after: row });
  res.status(201).json(row);
}));

r.patch('/permissions/:id/decision', requirePerm('leave', 'approve'), validate(decisionSchema), asyncHandler(async (req, res) => {
  const row = await loadForDecision(req, 'permission_requests');
  const approve = req.body.decision === 'approve';
  const patch = { status: approve ? 'approved' : 'rejected', decided_by: req.auth.userId, decided_at: new Date().toISOString(), decision_note: req.body.note ?? null, deduction_applied: false };
  let deduction = null;

  if (approve) {
    const cfg = await getSettings('leave');
    const month = row.request_date.slice(0, 7);
    const ev = evaluatePermission(await usedHours(row.employee_id, month), Number(row.hours), cfg.monthly_permission_hours);
    if (ev.exceeds) {
      const sal = unwrap(await db().from('employee_salary').select('basic_salary').eq('employee_id', row.employee_id).order('effective_from', { ascending: false }).limit(1).maybeSingle());
      const amount = deductionAmount(sal?.basic_salary, cfg.permission_excess_deduction, cfg.working_days_per_month);
      patch.deduction_applied = true;
      deduction = unwrap(await db().from('salary_deductions').insert({
        employee_id: row.employee_id, month: `${month}-01`, kind: 'permission', amount,
        reason: `Monthly permission allowance of ${cfg.monthly_permission_hours}h exceeded (${ev.usedAfter}h after ${row.request_date})${req.body.note ? `. ${req.body.note}` : ''}`,
        approved_by: req.auth.userId,
      }).select('id, amount').single());
    }
  }
  const updated = unwrap(await db().from('permission_requests').update(patch).eq('id', row.id).select(SELECT).single());
  await notifyEmployees([row.employee_id], { kind: 'leave_decision', title: `Permission ${approve ? 'approved' : 'rejected'}`, body: `${row.request_date}, ${row.hours}h${patch.deduction_applied ? ' — salary deduction applied (allowance exceeded)' : ''}`, link: '/leave' });
  await audit(req, { action: approve ? 'approve' : 'reject', entity: 'permission_request', entityId: row.id, before: { status: 'pending' }, after: { status: updated.status, deduction_applied: patch.deduction_applied, note: req.body.note } });
  // The amount is only shown to people allowed to see salary data.
  res.json({ ...updated, deduction_amount: deduction && can(req.auth.perms, 'employee_sensitive', 'view') ? Number(deduction.amount) : undefined });
}));

r.patch('/permissions/:id/cancel', requirePerm('leave', 'create'), asyncHandler(async (req, res) => {
  const row = unwrap(await db().from('permission_requests').select('*').eq('id', req.params.id).eq('employee_id', req.auth.employee.id).maybeSingle(), 'Request not found');
  if (row.status !== 'pending') throw new HttpError(409, 'Only pending requests can be cancelled');
  const updated = unwrap(await db().from('permission_requests').update({ status: 'cancelled' }).eq('id', row.id).select().single());
  await audit(req, { action: 'cancel', entity: 'permission_request', entityId: row.id });
  res.json(updated);
}));

module.exports = r;
