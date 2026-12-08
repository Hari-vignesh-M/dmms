const express = require('express');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams, HttpError } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { validate } = require('../../middleware/validate');
const { audit } = require('../../lib/audit');
const { notifyEmployees } = require('../../lib/notify');
const { can } = require('../../lib/permissions');
const { applyStage } = require('../videos/stage');

const r = express.Router();
const FINISHED = ['approved', 'delivered'];
const today = () => new Date().toISOString().slice(0, 10);

/** Per-client workload for the coordinator board. Pure, unit-tested. */
function summariseClient(client, videos, shoots, followUps, todayStr = today()) {
  const month = todayStr.slice(0, 7);
  const delivered = videos.filter((v) => v.stage === 'delivered');
  const nextShoot = shoots.filter((s) => s.shoot_date >= todayStr && s.status !== 'cancelled').map((s) => s.shoot_date).sort()[0] ?? null;
  return {
    client_id: client.id,
    business_name: client.business_name,
    status: client.status,
    videos_per_month: client.videos_per_month,
    delivered_this_month: delivered.filter((v) => (v.delivery_date || '').startsWith(month)).length,
    total: videos.length,
    pending: videos.filter((v) => v.stage !== 'delivered').length,
    overdue: videos.filter((v) => v.expected_delivery_date && v.expected_delivery_date < todayStr && !FINISHED.includes(v.stage)).length,
    awaiting_client: videos.filter((v) => v.stage === 'client_review').length,
    revisions_open: videos.filter((v) => v.stage === 'changes_requested').length,
    next_shoot: nextShoot,
    open_follow_ups: followUps.filter((f) => f.status === 'open').length,
    overdue_follow_ups: followUps.filter((f) => f.status === 'open' && f.due_date < todayStr).length,
  };
}

// Clients the coordinator is responsible for. scope=all (needs assign permission) shows every client.
r.get('/clients', requirePerm('coordinator', 'view'), asyncHandler(async (req, res) => {
  const all = req.query.scope === 'all';
  if (all && !can(req.auth.perms, 'coordinator', 'assign')) throw new HttpError(403, 'You can only view your own clients');
  let q = db().from('clients').select('id, business_name, status, videos_per_month, coordinator_id').neq('status', 'cancelled').order('business_name');
  if (!all) {
    const mine = unwrap(await db().from('client_team_assignments').select('client_id').eq('employee_id', req.auth.employee.id).eq('team', 'coordinator')).map((x) => x.client_id);
    if (!mine.length) return res.json([]);
    q = q.in('id', mine);
  }
  const clients = unwrap(await q);
  if (!clients.length) return res.json([]);
  const ids = clients.map((c) => c.id);
  const [videos, shoots, fups] = await Promise.all([
    db().from('videos').select('client_id, stage, expected_delivery_date, delivery_date').in('client_id', ids),
    db().from('shoot_schedules').select('client_id, shoot_date, status').in('client_id', ids),
    db().from('follow_ups').select('client_id, due_date, status').in('client_id', ids),
  ]);
  const by = (rows, id) => unwrap(rows).filter((x) => x.client_id === id);
  res.json(clients.map((c) => summariseClient(c, by(videos, c.id), by(shoots, c.id), by(fups, c.id))));
}));

// ── Follow-up reminders ──
const followSchema = z.object({
  client_id: z.string().uuid(),
  assigned_to: z.string().uuid().optional().nullable(),
  due_date: z.string().date(),
  note: z.string().trim().min(2).max(500),
});

r.get('/follow-ups', requirePerm('coordinator', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('follow_ups').select('*, client:clients(id,business_name), assignee:employees(id,full_name)', { count: 'exact' });
  q = q.eq('status', req.query.status === 'done' ? 'done' : 'open');
  if (req.query.client_id) q = q.eq('client_id', req.query.client_id);
  if (req.query.mine === '1') q = q.eq('assigned_to', req.auth.employee.id);
  const { data, error, count } = await q.order('due_date', { ascending: req.query.status !== 'done' }).range(from, to);
  res.json({ items: unwrap({ data, error }), total: count ?? 0, page, pageSize });
}));

r.post('/follow-ups', requirePerm('coordinator', 'create'), validate(followSchema), asyncHandler(async (req, res) => {
  const row = unwrap(await db().from('follow_ups').insert({ ...req.body, assigned_to: req.body.assigned_to ?? req.auth.employee.id, created_by: req.auth.userId }).select('*, client:clients(id,business_name)').single());
  if (row.assigned_to && row.assigned_to !== req.auth.employee.id) {
    await notifyEmployees([row.assigned_to], { kind: 'follow_up', title: 'Follow-up assigned', body: `${row.client?.business_name ?? ''}: ${row.note}`, link: '/coordinator' });
  }
  await audit(req, { action: 'create', entity: 'follow_up', entityId: row.id, after: row });
  res.status(201).json(row);
}));

r.patch('/follow-ups/:id/done', requirePerm('coordinator', 'edit'), asyncHandler(async (req, res) => {
  const row = unwrap(await db().from('follow_ups').update({ status: 'done', completed_at: new Date().toISOString() }).eq('id', req.params.id).select().maybeSingle(), 'Follow-up not found');
  await audit(req, { action: 'complete', entity: 'follow_up', entityId: row.id });
  res.json(row);
}));

r.delete('/follow-ups/:id', requirePerm('coordinator', 'delete'), asyncHandler(async (req, res) => {
  unwrap(await db().from('follow_ups').select('id').eq('id', req.params.id).maybeSingle(), 'Follow-up not found');
  unwrap(await db().from('follow_ups').delete().eq('id', req.params.id));
  await audit(req, { action: 'delete', entity: 'follow_up', entityId: req.params.id });
  res.status(204).end();
}));

// ── Client feedback & revisions ──
const feedbackSchema = z.object({
  client_id: z.string().uuid(),
  video_id: z.string().uuid().optional().nullable(),
  feedback: z.string().trim().min(2).max(2000),
  is_revision: z.boolean().optional(),
});

r.get('/feedback', requirePerm('coordinator', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('client_feedback').select('*, client:clients(id,business_name), video:videos(id,title), by:users(email)', { count: 'exact' });
  if (req.query.client_id) q = q.eq('client_id', req.query.client_id);
  const { data, error, count } = await q.order('created_at', { ascending: false }).range(from, to);
  res.json({ items: unwrap({ data, error }), total: count ?? 0, page, pageSize });
}));

r.post('/feedback', requirePerm('coordinator', 'create'), validate(feedbackSchema), asyncHandler(async (req, res) => {
  const { is_revision: revision = false, video_id: videoId } = req.body;
  if (revision && !videoId) throw new HttpError(400, 'Choose the video that needs changes');
  if (videoId) {
    const v = unwrap(await db().from('videos').select('id, client_id').eq('id', videoId).maybeSingle(), 'Video not found');
    if (v.client_id !== req.body.client_id) throw new HttpError(400, 'That video belongs to a different client');
  }
  if (revision && !(can(req.auth.perms, 'videos', 'edit') || can(req.auth.perms, 'delivery', 'edit'))) {
    throw new HttpError(403, 'You do not have permission to change video stages');
  }
  const row = unwrap(await db().from('client_feedback').insert({ ...req.body, is_revision: revision, created_by: req.auth.userId }).select().single());
  if (revision) {
    await applyStage(videoId, 'changes_requested', { note: req.body.feedback, userId: req.auth.userId });
    const team = unwrap(await db().from('video_assignments').select('employee_id').eq('video_id', videoId));
    await notifyEmployees(team.map((t) => t.employee_id), { kind: 'changes_requested', title: 'Client revision requested', body: req.body.feedback.slice(0, 120), link: `/videos/${videoId}` });
  }
  await audit(req, { action: revision ? 'revision_feedback' : 'feedback', entity: 'client', entityId: req.body.client_id, after: { video_id: videoId, revision } });
  res.status(201).json(row);
}));

module.exports = r;
module.exports.summariseClient = summariseClient;
