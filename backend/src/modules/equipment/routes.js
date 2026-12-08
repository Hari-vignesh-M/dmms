const express = require('express');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams, HttpError } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { validate } = require('../../middleware/validate');
const { audit, redact } = require('../../lib/audit');
const { notifyEmployees } = require('../../lib/notify');
const { CATEGORIES, MANUAL_STATUSES, RETURN_OUTCOMES, openAssignment, canIssue, isOverdue, summariseEquipment } = require('../../lib/equipment');

const r = express.Router();
const ASSIGN_SELECT = 'id, team, issue_date, expected_return_date, actual_return_date, damage_details, employee:employees(id, full_name)';
const SELECT = `*, assignments:equipment_assignments(${ASSIGN_SELECT})`;
const today = () => new Date().toISOString().slice(0, 10);
const txt = (n) => z.string().trim().max(n).optional().nullable();

const shape = {
  name: z.string().trim().min(2).max(120),
  category: z.enum(CATEGORIES),
  brand: txt(80), model: txt(80), serial_number: txt(80),
  purchase_date: z.string().date().optional().nullable(),
  purchase_price: z.number().min(0).max(1e9).optional().nullable(),
  condition: z.enum(['new', 'good', 'fair', 'poor']).optional(),
  status: z.enum(MANUAL_STATUSES).optional(),
  remarks: txt(500),
};
const createSchema = z.object({ ...shape, equipment_code: z.string().trim().min(2).max(30).optional() });
const updateSchema = z.object(shape).partial().strict();

const withCurrent = (row) => ({ ...row, current: openAssignment(row.assignments), overdue: isOverdue(openAssignment(row.assignments), today()) });

async function nextCode() {
  const { count } = await db().from('equipment').select('id', { count: 'exact', head: true });
  return `EQ-${String((count ?? 0) + 1).padStart(4, '0')}`;
}

r.get('/', requirePerm('equipment', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('equipment').select(SELECT, { count: 'exact' });
  for (const f of ['category', 'status']) if (req.query[f]) q = q.eq(f, req.query[f]);
  const term = String(req.query.search || '').trim().replace(/[,()%]/g, ' ');
  if (term) q = q.or(`name.ilike.%${term}%,equipment_code.ilike.%${term}%,brand.ilike.%${term}%,serial_number.ilike.%${term}%`);
  const { data, error, count } = await q.order('created_at', { ascending: false }).range(from, to);
  res.json({ items: unwrap({ data, error }).map(withCurrent), total: count ?? 0, page, pageSize });
}));

r.get('/summary', requirePerm('equipment', 'view'), asyncHandler(async (_req, res) => {
  const items = unwrap(await db().from('equipment').select('category, status, purchase_price, assignments:equipment_assignments(actual_return_date, expected_return_date)'));
  const maint = unwrap(await db().from('equipment_maintenance').select('cost'));
  res.json({ ...summariseEquipment(items, today()), maintenance_cost: maint.reduce((s, m) => s + Number(m.cost || 0), 0) });
}));

// Items currently issued to the signed-in employee (their own kit).
r.get('/mine', requirePerm('equipment', 'view'), asyncHandler(async (req, res) => {
  const rows = unwrap(await db().from('equipment_assignments').select(`${ASSIGN_SELECT}, equipment:equipment(id, equipment_code, name, category, brand, model)`).eq('employee_id', req.auth.employee.id).is('actual_return_date', null).order('issue_date', { ascending: false }));
  res.json(rows);
}));

r.get('/:id', requirePerm('equipment', 'view'), asyncHandler(async (req, res) => {
  const row = unwrap(await db().from('equipment').select(SELECT).eq('id', req.params.id).maybeSingle(), 'Equipment not found');
  const maintenance = unwrap(await db().from('equipment_maintenance').select('*').eq('equipment_id', req.params.id).order('maintenance_date', { ascending: false }));
  const history = [...row.assignments].sort((a, b) => (a.issue_date < b.issue_date ? 1 : -1));
  res.json({ ...withCurrent(row), assignments: history, maintenance });
}));

r.post('/', requirePerm('equipment', 'create'), validate(createSchema), asyncHandler(async (req, res) => {
  const body = { ...req.body, equipment_code: (req.body.equipment_code || (await nextCode())).toUpperCase() };
  const row = unwrap(await db().from('equipment').insert(body).select('*').single());
  await audit(req, { action: 'create', entity: 'equipment', entityId: row.id, after: redact(row) });
  res.status(201).json(row);
}));

r.put('/:id', requirePerm('equipment', 'edit'), validate(updateSchema), asyncHandler(async (req, res) => {
  const before = unwrap(await db().from('equipment').select('*').eq('id', req.params.id).maybeSingle(), 'Equipment not found');
  if (req.body.status && ['assigned', 'in_use'].includes(before.status)) throw new HttpError(409, 'This item is issued. Record its return before changing the status.');
  const row = unwrap(await db().from('equipment').update(req.body).eq('id', req.params.id).select('*').single());
  await audit(req, { action: 'update', entity: 'equipment', entityId: row.id, before: redact(before), after: redact(row) });
  res.json(row);
}));

r.delete('/:id', requirePerm('equipment', 'delete'), asyncHandler(async (req, res) => {
  const before = unwrap(await db().from('equipment').select('*').eq('id', req.params.id).maybeSingle(), 'Equipment not found');
  if (['assigned', 'in_use'].includes(before.status)) throw new HttpError(409, 'Return the item before deleting it');
  unwrap(await db().from('equipment').delete().eq('id', req.params.id));
  await audit(req, { action: 'delete', entity: 'equipment', entityId: req.params.id, before: redact(before) });
  res.status(204).end();
}));

// ───────────── Issue / return ─────────────
const issueSchema = z.object({
  employee_id: z.string().uuid().optional().nullable(),
  team: z.string().trim().max(80).optional().nullable(),
  issue_date: z.string().date().optional(),
  expected_return_date: z.string().date().optional().nullable(),
}).refine((v) => v.employee_id || v.team, { message: 'Choose an employee or enter a team', path: ['employee_id'] })
  .refine((v) => !v.expected_return_date || v.expected_return_date >= (v.issue_date || today()), { message: 'Expected return must be on or after the issue date', path: ['expected_return_date'] });

r.post('/:id/issue', requirePerm('equipment', 'assign'), validate(issueSchema), asyncHandler(async (req, res) => {
  const item = unwrap(await db().from('equipment').select('*').eq('id', req.params.id).maybeSingle(), 'Equipment not found');
  if (!canIssue(item.status)) throw new HttpError(409, `This item is ${item.status.replace('_', ' ')} and cannot be issued`);
  const row = unwrap(await db().from('equipment_assignments').insert({ ...req.body, equipment_id: item.id, issue_date: req.body.issue_date || today() }).select(ASSIGN_SELECT).single());
  unwrap(await db().from('equipment').update({ status: 'assigned' }).eq('id', item.id));
  await notifyEmployees([req.body.employee_id], { kind: 'equipment', title: 'Equipment issued to you', body: `${item.name} (${item.equipment_code})${req.body.expected_return_date ? ` — return by ${req.body.expected_return_date}` : ''}`, link: '/equipment' });
  await audit(req, { action: 'issue', entity: 'equipment', entityId: item.id, after: { assignment: row.id, employee_id: req.body.employee_id, team: req.body.team } });
  res.status(201).json(row);
}));

const returnSchema = z.object({
  outcome: z.enum(RETURN_OUTCOMES).default('available'),
  return_date: z.string().date().optional(),
  damage_details: z.string().trim().max(500).optional().nullable(),
  condition: z.enum(['new', 'good', 'fair', 'poor']).optional(),
}).refine((v) => v.outcome !== 'damaged' || (v.damage_details && v.damage_details.length >= 3), { message: 'Describe the damage', path: ['damage_details'] });

r.post('/:id/return', requirePerm('equipment', 'assign'), validate(returnSchema), asyncHandler(async (req, res) => {
  const item = unwrap(await db().from('equipment').select(SELECT).eq('id', req.params.id).maybeSingle(), 'Equipment not found');
  const open = openAssignment(item.assignments);
  if (!open) throw new HttpError(409, 'This item is not currently issued');
  const date = req.body.return_date || today();
  if (date < open.issue_date) throw new HttpError(400, 'Return date is before the issue date');
  unwrap(await db().from('equipment_assignments').update({ actual_return_date: date, damage_details: req.body.damage_details ?? null }).eq('id', open.id));
  const patch = { status: req.body.outcome, ...(req.body.condition ? { condition: req.body.condition } : {}), ...(req.body.outcome === 'damaged' ? { condition: 'poor' } : {}) };
  const row = unwrap(await db().from('equipment').update(patch).eq('id', item.id).select('*').single());
  if (req.body.outcome !== 'available') {
    const mgr = unwrap(await db().from('employees').select('id, role:roles!inner(is_super_admin)').eq('role.is_super_admin', true));
    await notifyEmployees(mgr.map((m) => m.id), { kind: 'equipment', title: `Equipment returned ${req.body.outcome.replace('_', ' ')}`, body: `${item.name} (${item.equipment_code})${req.body.damage_details ? ` — ${req.body.damage_details}` : ''}`, link: '/equipment' });
  }
  await audit(req, { action: 'return', entity: 'equipment', entityId: item.id, before: { status: item.status }, after: { status: row.status, damage: req.body.damage_details } });
  res.json(row);
}));

// ───────────── Maintenance ─────────────
const maintSchema = z.object({
  maintenance_date: z.string().date().optional(),
  description: z.string().trim().min(3).max(500),
  cost: z.number().min(0).max(1e9).default(0),
  mark_under_maintenance: z.boolean().default(false),
});

r.post('/:id/maintenance', requirePerm('equipment', 'edit'), validate(maintSchema), asyncHandler(async (req, res) => {
  const item = unwrap(await db().from('equipment').select('id, status, name').eq('id', req.params.id).maybeSingle(), 'Equipment not found');
  const { mark_under_maintenance, ...rec } = req.body;
  const row = unwrap(await db().from('equipment_maintenance').insert({ ...rec, equipment_id: item.id }).select('*').single());
  if (mark_under_maintenance) {
    if (['assigned', 'in_use'].includes(item.status)) throw new HttpError(409, 'Return the item before sending it for maintenance');
    unwrap(await db().from('equipment').update({ status: 'under_maintenance' }).eq('id', item.id));
  }
  await audit(req, { action: 'maintenance', entity: 'equipment', entityId: item.id, after: row });
  res.status(201).json(row);
}));

module.exports = r;
