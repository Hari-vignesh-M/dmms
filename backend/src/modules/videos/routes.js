const express = require('express');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams, HttpError } = require('../../lib/http');
const { requirePerm, requireAny } = require('../../middleware/authorize');
const { validate } = require('../../middleware/validate');
const { audit } = require('../../lib/audit');
const { notifyEmployees } = require('../../lib/notify');
const { STAGES, applyStage } = require('./stage');

const r = express.Router();
const SELECT = '*, client:clients(id,business_name), project:client_projects(id,name), assignments:video_assignments(id, role, employee:employees(id,full_name))';
const date = z.string().date().optional().nullable();

const createSchema = z.object({
  project_id: z.string().uuid(),
  title: z.string().trim().min(2).max(160),
  expected_delivery_date: date,
  editing_deadline: date,
  raw_footage_link: z.string().trim().url().optional().nullable(),
});
const updateSchema = z.object({
  title: z.string().trim().min(2).max(160).optional(),
  expected_delivery_date: date,
  editing_deadline: date,
  editing_start_date: date,
  editing_completed_date: date,
  client_review_date: date,
  raw_footage_link: z.string().trim().url().optional().nullable(),
  final_video_link: z.string().trim().url().optional().nullable(),
}).strict();
const stageSchema = z.object({ stage: z.enum(STAGES), note: z.string().trim().max(500).optional() });
const assignSchema = z.object({
  assignments: z.array(z.object({ employee_id: z.string().uuid(), role: z.enum(['cameraman', 'editor', 'coordinator']) })).max(30),
});

r.get('/', requirePerm('videos', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('videos').select(SELECT, { count: 'exact' });
  for (const f of ['project_id', 'client_id', 'stage']) if (req.query[f]) q = q.eq(f, req.query[f]);
  if (req.query.employee_id || req.query.role) {
    let a = db().from('video_assignments').select('video_id');
    if (req.query.employee_id) a = a.eq('employee_id', req.query.employee_id);
    if (req.query.role) a = a.eq('role', req.query.role);
    const ids = unwrap(await a).map((x) => x.video_id);
    if (!ids.length) return res.json({ items: [], total: 0, page, pageSize });
    q = q.in('id', ids);
  }
  const term = String(req.query.search || '').trim().replace(/[,()%]/g, ' ');
  if (term) q = q.ilike('title', `%${term}%`);
  const { data, error, count } = await q.order('created_at', { ascending: false }).range(from, to);
  res.json({ items: unwrap({ data, error }), total: count ?? 0, page, pageSize });
}));

r.get('/:id', requirePerm('videos', 'view'), asyncHandler(async (req, res) => {
  res.json(unwrap(await db().from('videos').select(SELECT).eq('id', req.params.id).maybeSingle(), 'Video not found'));
}));

r.get('/:id/history', requirePerm('videos', 'view'), asyncHandler(async (req, res) => {
  res.json(unwrap(await db().from('video_status_history').select('id, from_stage, to_stage, note, created_at, by:users(email)').eq('video_id', req.params.id).order('created_at', { ascending: false })));
}));

r.post('/', requirePerm('videos', 'create'), validate(createSchema), asyncHandler(async (req, res) => {
  const project = unwrap(await db().from('client_projects').select('id, client_id').eq('id', req.body.project_id).maybeSingle(), 'Project not found');
  const row = unwrap(await db().from('videos').insert({ ...req.body, client_id: project.client_id }).select(SELECT).single());
  unwrap(await db().from('video_status_history').insert({ video_id: row.id, from_stage: null, to_stage: 'planning', changed_by: req.auth.userId, note: 'Video created' }));
  await audit(req, { action: 'create', entity: 'video', entityId: row.id, after: row });
  res.status(201).json(row);
}));

r.put('/:id', requirePerm('videos', 'edit'), validate(updateSchema), asyncHandler(async (req, res) => {
  const before = unwrap(await db().from('videos').select('*').eq('id', req.params.id).maybeSingle(), 'Video not found');
  const row = unwrap(await db().from('videos').update(req.body).eq('id', req.params.id).select(SELECT).single());
  await audit(req, { action: 'update', entity: 'video', entityId: row.id, before, after: row });
  res.json(row);
}));

r.patch('/:id/stage', requireAny(['videos', 'edit'], ['delivery', 'edit']), validate(stageSchema), asyncHandler(async (req, res) => {
  const before = unwrap(await db().from('videos').select('stage, title').eq('id', req.params.id).maybeSingle(), 'Video not found');
  await applyStage(req.params.id, req.body.stage, { note: req.body.note, userId: req.auth.userId });
  const row = unwrap(await db().from('videos').select(SELECT).eq('id', req.params.id).single());
  await audit(req, { action: 'change_stage', entity: 'video', entityId: req.params.id, before: { stage: before.stage }, after: { stage: req.body.stage } });

  // Tell the people involved about notable transitions.
  const kinds = { changes_requested: 'Client revision requested', delivered: 'Delivery completed', editing_assigned: 'Editing assigned' };
  if (kinds[req.body.stage]) {
    await notifyEmployees(row.assignments.map((a) => a.employee.id).filter((id) => id !== req.auth.employee.id), {
      kind: req.body.stage, title: kinds[req.body.stage], body: `${row.title} — ${row.client?.business_name ?? ''}`, link: `/videos/${row.id}`,
    });
  }
  res.json(row);
}));

r.put('/:id/assignments', requirePerm('videos', 'assign'), validate(assignSchema), asyncHandler(async (req, res) => {
  unwrap(await db().from('videos').select('id').eq('id', req.params.id).maybeSingle(), 'Video not found');
  const seen = new Set();
  const rows = req.body.assignments.filter((a) => { const k = `${a.employee_id}:${a.role}`; return seen.has(k) ? false : seen.add(k); }).map((a) => ({ ...a, video_id: req.params.id }));
  const prev = unwrap(await db().from('video_assignments').select('employee_id').eq('video_id', req.params.id)).map((x) => x.employee_id);
  unwrap(await db().from('video_assignments').delete().eq('video_id', req.params.id));
  if (rows.length) unwrap(await db().from('video_assignments').insert(rows));
  const fresh = rows.map((a) => a.employee_id).filter((id) => !prev.includes(id) && id !== req.auth.employee.id);
  const video = unwrap(await db().from('videos').select('title, client:clients(business_name)').eq('id', req.params.id).single());
  await notifyEmployees(fresh, { kind: 'video_assigned', title: 'New video assigned to you', body: `${video.title} — ${video.client?.business_name ?? ''}`, link: `/videos/${req.params.id}` });
  await audit(req, { action: 'set_assignments', entity: 'video', entityId: req.params.id, after: { assignments: rows.map(({ employee_id, role }) => ({ employee_id, role })) } });
  res.json({ count: rows.length });
}));

r.delete('/:id', requirePerm('videos', 'delete'), asyncHandler(async (req, res) => {
  const before = unwrap(await db().from('videos').select('*').eq('id', req.params.id).maybeSingle(), 'Video not found');
  if (['approved', 'delivered'].includes(before.stage)) throw new HttpError(409, 'Approved or delivered videos cannot be deleted');
  unwrap(await db().from('videos').delete().eq('id', req.params.id));
  await audit(req, { action: 'delete', entity: 'video', entityId: req.params.id, before });
  res.status(204).end();
}));

module.exports = r;
