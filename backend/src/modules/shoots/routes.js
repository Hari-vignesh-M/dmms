const express = require('express');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams, HttpError } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { validate } = require('../../middleware/validate');
const { audit } = require('../../lib/audit');
const { notifyEmployees } = require('../../lib/notify');
const { applyStage } = require('../videos/stage');

const r = express.Router();
const SELECT = '*, client:clients(id,business_name), project:client_projects(id,name), cameraman:employees(id,full_name)';
const txt = (n) => z.string().trim().max(n).optional().nullable();

const base = {
  client_id: z.string().uuid(),
  project_id: z.string().uuid().optional().nullable(),
  cameraman_id: z.string().uuid().optional().nullable(),
  shoot_date: z.string().date(),
  location: txt(200),
  description: txt(1000),
  planned_videos: z.number().int().min(0).max(500).optional(),
  notes: txt(1000),
};
const createSchema = z.object(base);
const updateSchema = z.object(base).partial().strict();
const progressSchema = z.object({
  status: z.enum(['scheduled', 'in_progress', 'completed', 'cancelled']).optional(),
  actual_videos: z.number().int().min(0).max(500).optional(),
  notes: txt(1000),
}).strict();
const uploadSchema = z.object({
  file_name: z.string().trim().min(1).max(200),
  storage_link: z.string().trim().url().max(1000),
  video_id: z.string().uuid().optional().nullable(),
});

r.get('/', requirePerm('cameraman', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('shoot_schedules').select(SELECT, { count: 'exact' });
  for (const f of ['client_id', 'cameraman_id', 'status']) if (req.query[f]) q = q.eq(f, req.query[f]);
  if (req.query.from) q = q.gte('shoot_date', req.query.from);
  if (req.query.to) q = q.lte('shoot_date', req.query.to);
  const term = String(req.query.search || '').trim().replace(/[,()%]/g, ' ');
  if (term) q = q.or(`location.ilike.%${term}%,description.ilike.%${term}%`);
  const { data, error, count } = await q.order('shoot_date', { ascending: false }).range(from, to);
  res.json({ items: unwrap({ data, error }), total: count ?? 0, page, pageSize });
}));

r.get('/:id', requirePerm('cameraman', 'view'), asyncHandler(async (req, res) => {
  res.json(unwrap(await db().from('shoot_schedules').select(SELECT).eq('id', req.params.id).maybeSingle(), 'Shoot not found'));
}));

r.post('/', requirePerm('cameraman', 'create'), validate(createSchema), asyncHandler(async (req, res) => {
  const row = unwrap(await db().from('shoot_schedules').insert(req.body).select(SELECT).single());
  await notifyEmployees([row.cameraman_id], { kind: 'shoot_scheduled', title: 'Shoot scheduled', body: `${row.client?.business_name ?? ''} on ${row.shoot_date}${row.location ? ` at ${row.location}` : ''}`, link: '/cameraman' });
  await audit(req, { action: 'create', entity: 'shoot', entityId: row.id, after: row });
  res.status(201).json(row);
}));

r.put('/:id', requirePerm('cameraman', 'edit'), validate(updateSchema), asyncHandler(async (req, res) => {
  const before = unwrap(await db().from('shoot_schedules').select('*').eq('id', req.params.id).maybeSingle(), 'Shoot not found');
  const row = unwrap(await db().from('shoot_schedules').update(req.body).eq('id', req.params.id).select(SELECT).single());
  if (req.body.cameraman_id && req.body.cameraman_id !== before.cameraman_id) {
    await notifyEmployees([req.body.cameraman_id], { kind: 'shoot_scheduled', title: 'Shoot assigned to you', body: `${row.client?.business_name ?? ''} on ${row.shoot_date}`, link: '/cameraman' });
  }
  await audit(req, { action: 'update', entity: 'shoot', entityId: row.id, before, after: row });
  res.json(row);
}));

// Cameramen update shooting progress.
r.patch('/:id/progress', requirePerm('cameraman', 'edit'), validate(progressSchema), asyncHandler(async (req, res) => {
  const before = unwrap(await db().from('shoot_schedules').select('*').eq('id', req.params.id).maybeSingle(), 'Shoot not found');
  const row = unwrap(await db().from('shoot_schedules').update(req.body).eq('id', req.params.id).select(SELECT).single());
  await audit(req, { action: 'progress', entity: 'shoot', entityId: row.id, before: { status: before.status, actual: before.actual_videos }, after: req.body });
  res.json(row);
}));

r.delete('/:id', requirePerm('cameraman', 'delete'), asyncHandler(async (req, res) => {
  const before = unwrap(await db().from('shoot_schedules').select('*').eq('id', req.params.id).maybeSingle(), 'Shoot not found');
  unwrap(await db().from('shoot_schedules').delete().eq('id', req.params.id));
  await audit(req, { action: 'delete', entity: 'shoot', entityId: req.params.id, before });
  res.status(204).end();
}));

// Footage uploads are recorded as links (Drive / storage). Raw files are not proxied through the API.
r.get('/:id/uploads', requirePerm('cameraman', 'view'), asyncHandler(async (req, res) => {
  res.json(unwrap(await db().from('video_uploads').select('id, file_name, storage_link, uploaded_at, video:videos(id,title), by:users(email)').eq('shoot_id', req.params.id).order('uploaded_at', { ascending: false })));
}));

r.post('/:id/uploads', requirePerm('cameraman', 'create'), validate(uploadSchema), asyncHandler(async (req, res) => {
  const shoot = unwrap(await db().from('shoot_schedules').select('id, client_id, client:clients(business_name)').eq('id', req.params.id).maybeSingle(), 'Shoot not found');
  if (req.body.video_id) {
    const v = unwrap(await db().from('videos').select('id, client_id').eq('id', req.body.video_id).maybeSingle(), 'Video not found');
    if (v.client_id !== shoot.client_id) throw new HttpError(400, 'That video belongs to a different client');
  }
  const row = unwrap(await db().from('video_uploads').insert({ ...req.body, shoot_id: shoot.id, uploaded_by: req.auth.userId }).select('id, file_name, storage_link, uploaded_at').single());
  if (req.body.video_id) {
    unwrap(await db().from('videos').update({ raw_footage_link: req.body.storage_link, shoot_id: shoot.id }).eq('id', req.body.video_id));
    await applyStage(req.body.video_id, 'raw_footage_uploaded', { note: `Raw footage uploaded: ${req.body.file_name}`, userId: req.auth.userId });
    const assigned = unwrap(await db().from('video_assignments').select('employee_id').eq('video_id', req.body.video_id));
    await notifyEmployees(assigned.map((a) => a.employee_id), { kind: 'upload_completed', title: 'Raw footage uploaded', body: `${req.body.file_name} — ${shoot.client?.business_name ?? ''}`, link: `/videos/${req.body.video_id}` });
  }
  await audit(req, { action: 'add_upload', entity: 'shoot', entityId: shoot.id, after: { file: req.body.file_name } });
  res.status(201).json(row);
}));

r.delete('/:id/uploads/:uploadId', requirePerm('cameraman', 'delete'), asyncHandler(async (req, res) => {
  const u = unwrap(await db().from('video_uploads').select('*').eq('id', req.params.uploadId).eq('shoot_id', req.params.id).maybeSingle(), 'Upload not found');
  unwrap(await db().from('video_uploads').delete().eq('id', u.id));
  await audit(req, { action: 'remove_upload', entity: 'shoot', entityId: req.params.id, before: { file: u.file_name } });
  res.status(204).end();
}));

module.exports = r;
