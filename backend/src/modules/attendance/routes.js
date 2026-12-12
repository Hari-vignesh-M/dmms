const express = require('express');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams, HttpError } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { validate } = require('../../middleware/validate');
const { audit } = require('../../lib/audit');
const { can } = require('../../lib/permissions');
const { getSettings } = require('../../lib/settings');
const { computeDay, overtimeAmount, localDate, summariseMonth } = require('../../lib/attendance');

const r = express.Router();
const SELECT = '*, employee:employees(id, full_name, employee_code, department_id)';
const monthRe = /^\d{4}-(0[1-9]|1[0-2])$/;

const seesTeam = (req) => can(req.auth.perms, 'attendance_team', 'view');
const editsTeam = (req) => can(req.auth.perms, 'attendance_team', 'edit');

/** Own records unless the user has team access and asks for someone else / everyone. */
function scopeEmployee(req) {
  if (!seesTeam(req)) return req.auth.employee.id;
  return req.query.employee_id || null; // null = everyone
}

function monthRange(month) {
  const [y, m] = month.split('-').map(Number);
  const from = `${month}-01`;
  const to = new Date(Date.UTC(y, m, 0)).toISOString().slice(0, 10);
  return { from, to };
}

/** Recompute derived figures and the overtime record for one attendance row. */
async function recompute(attendanceRow, employee, cfg) {
  const calc = computeDay({ checkIn: attendanceRow.check_in, checkOut: attendanceRow.check_out }, cfg, { departmentId: employee.department_id });
  const row = unwrap(await db().from('attendance').update(calc).eq('id', attendanceRow.id).select(SELECT).single());
  if (calc.overtime_minutes > 0) {
    unwrap(await db().from('overtime_records').upsert({
      employee_id: attendanceRow.employee_id, work_date: attendanceRow.work_date, overtime_minutes: calc.overtime_minutes,
      rate_per_hour: cfg.overtime_rate_per_hour, amount: overtimeAmount(calc.overtime_minutes, cfg.overtime_rate_per_hour),
    }, { onConflict: 'employee_id,work_date' }));
  } else {
    await db().from('overtime_records').delete().eq('employee_id', attendanceRow.employee_id).eq('work_date', attendanceRow.work_date);
  }
  return row;
}

r.get('/today', requirePerm('attendance', 'view'), asyncHandler(async (req, res) => {
  const cfg = await getSettings('attendance');
  const day = localDate(new Date(), cfg.utc_offset_minutes);
  const row = unwrap(await db().from('attendance').select('*').eq('employee_id', req.auth.employee.id).eq('work_date', day).maybeSingle());
  res.json({ work_date: day, record: row, standard_minutes: cfg.standard_minutes, utc_offset_minutes: cfg.utc_offset_minutes, overtime_rate_per_hour: cfg.overtime_rate_per_hour });
}));

// Position captured by the app when punching. Required: a punch without it is rejected.
const locationSchema = z.object({
  lat: z.number().min(-90).max(90),
  lng: z.number().min(-180).max(180),
  accuracy_m: z.number().min(0).max(100000).optional().nullable(),
}).strict();

/** Column values for one punch: `check_in_*` or `check_out_*`. */
const locationColumns = (prefix, loc) => ({
  [`${prefix}_lat`]: loc.lat,
  [`${prefix}_lng`]: loc.lng,
  [`${prefix}_accuracy_m`]: loc.accuracy_m ?? null,
});

r.post('/check-in', requirePerm('attendance', 'view'), validate(locationSchema), asyncHandler(async (req, res) => {
  const cfg = await getSettings('attendance');
  const now = new Date();
  const day = localDate(now, cfg.utc_offset_minutes);
  const existing = unwrap(await db().from('attendance').select('*').eq('employee_id', req.auth.employee.id).eq('work_date', day).maybeSingle());
  if (existing?.check_in) throw new HttpError(409, 'You have already checked in today');
  if (existing?.status === 'leave') throw new HttpError(409, 'You are on approved leave today');
  const base = { employee_id: req.auth.employee.id, work_date: day, check_in: now.toISOString(), status: 'present', ...locationColumns('check_in', req.body) };
  const row = existing
    ? unwrap(await db().from('attendance').update(base).eq('id', existing.id).select('*').single())
    : unwrap(await db().from('attendance').insert(base).select('*').single());
  const done = await recompute(row, req.auth.employee, cfg);
  await audit(req, { action: 'check_in', entity: 'attendance', entityId: done.id });
  res.status(201).json(done);
}));

r.post('/check-out', requirePerm('attendance', 'view'), validate(locationSchema), asyncHandler(async (req, res) => {
  const cfg = await getSettings('attendance');
  const now = new Date();
  const open = unwrap(await db().from('attendance').select('*').eq('employee_id', req.auth.employee.id).not('check_in', 'is', null).is('check_out', null).order('check_in', { ascending: false }).limit(1).maybeSingle());
  if (!open) throw new HttpError(409, 'You have not checked in');
  if (now - new Date(open.check_in) > 20 * 3600 * 1000) throw new HttpError(409, 'This check-in is more than 20 hours old. Ask a manager to correct it.');
  const row = unwrap(await db().from('attendance').update({ check_out: now.toISOString(), ...locationColumns('check_out', req.body) }).eq('id', open.id).select('*').single());
  const done = await recompute(row, req.auth.employee, cfg);
  await audit(req, { action: 'check_out', entity: 'attendance', entityId: done.id });
  res.json(done);
}));

// Daily list / history. Range defaults to the current month.
r.get('/', requirePerm('attendance', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  const month = monthRe.test(req.query.month || '') ? req.query.month : new Date().toISOString().slice(0, 7);
  const range = monthRange(month);
  let q = db().from('attendance').select(SELECT, { count: 'exact' });
  const emp = scopeEmployee(req);
  if (emp) q = q.eq('employee_id', emp);
  if (req.query.date && /^\d{4}-\d{2}-\d{2}$/.test(req.query.date)) q = q.eq('work_date', req.query.date);
  else q = q.gte('work_date', range.from).lte('work_date', range.to);
  const { data, error, count } = await q.order('work_date', { ascending: false }).range(from, to);
  res.json({ items: unwrap({ data, error }), total: count ?? 0, page, pageSize });
}));

// Manual correction / entry by a manager.
const manualSchema = z.object({
  employee_id: z.string().uuid(),
  work_date: z.string().date(),
  check_in: z.string().datetime({ offset: true }).optional().nullable(),
  check_out: z.string().datetime({ offset: true }).optional().nullable(),
  status: z.enum(['present', 'absent', 'leave', 'half_day', 'holiday']).optional(),
  note: z.string().trim().max(300).optional(),
}).refine((v) => !v.check_in || !v.check_out || new Date(v.check_out) > new Date(v.check_in), { message: 'Check-out must be after check-in', path: ['check_out'] });

r.post('/manual', requirePerm('attendance_team', 'edit'), validate(manualSchema), asyncHandler(async (req, res) => {
  const cfg = await getSettings('attendance');
  const emp = unwrap(await db().from('employees').select('id, department_id').eq('id', req.body.employee_id).maybeSingle(), 'Employee not found');
  const { note, ...fields } = req.body;
  const before = unwrap(await db().from('attendance').select('*').eq('employee_id', emp.id).eq('work_date', fields.work_date).maybeSingle());
  const payload = { ...fields, status: fields.status ?? (fields.check_in ? 'present' : 'absent') };
  const saved = unwrap(await db().from('attendance').upsert(payload, { onConflict: 'employee_id,work_date' }).select('*').single());
  const done = await recompute(saved, emp, cfg);
  await audit(req, { action: before ? 'manual_update' : 'manual_create', entity: 'attendance', entityId: done.id, before, after: { ...payload, note } });
  res.status(201).json(done);
}));

// Monthly report: one row per employee (team) or just you.
r.get('/report', requirePerm('attendance', 'view'), asyncHandler(async (req, res) => {
  const month = monthRe.test(req.query.month || '') ? req.query.month : new Date().toISOString().slice(0, 7);
  const { from, to } = monthRange(month);
  const cfg = await getSettings('attendance');
  const emp = scopeEmployee(req);

  let eq = db().from('employees').select('id, full_name, employee_code, department:departments(name)').not('employment_status', 'in', '(resigned,terminated)').order('full_name');
  if (emp) eq = eq.eq('id', emp);
  const employees = unwrap(await eq);
  if (!employees.length) return res.json({ month, items: [] });
  const ids = employees.map((e) => e.id);

  const [att, leaves, perms] = await Promise.all([
    db().from('attendance').select('employee_id, check_in, worked_minutes, late_minutes, early_leave_minutes, overtime_minutes').in('employee_id', ids).gte('work_date', from).lte('work_date', to),
    db().from('leave_requests').select('employee_id').in('employee_id', ids).eq('status', 'approved').gte('leave_date', from).lte('leave_date', to),
    db().from('permission_requests').select('employee_id, hours').in('employee_id', ids).eq('status', 'approved').gte('request_date', from).lte('request_date', to),
  ]);
  const [a, l, p] = [unwrap(att), unwrap(leaves), unwrap(perms)];
  const items = employees.map((e) => ({
    employee_id: e.id, name: e.full_name, code: e.employee_code, department: e.department?.name ?? null,
    ...summariseMonth({
      rows: a.filter((x) => x.employee_id === e.id),
      rate: cfg.overtime_rate_per_hour,
      leaveDays: l.filter((x) => x.employee_id === e.id).length,
      permissionHours: p.filter((x) => x.employee_id === e.id).reduce((s, x) => s + Number(x.hours), 0),
    }),
  }));
  res.json({ month, rate_per_hour: cfg.overtime_rate_per_hour, items });
}));

module.exports = r;
