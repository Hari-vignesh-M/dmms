const express = require('express');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');

const r = express.Router();
const SELECT = '*, client:clients(id,business_name), project:client_projects(id,name), assignments:video_assignments(id, role, employee:employees(id,full_name))';
const FINISHED = ['approved', 'delivered'];
const today = () => new Date().toISOString().slice(0, 10);

/** Client approval status derived from the production stage. */
function approvalStatus(stage) {
  if (FINISHED.includes(stage)) return 'approved';
  if (stage === 'client_review') return 'under_review';
  if (stage === 'changes_requested') return 'rejected';
  return 'pending';
}

/** KPI counts for the delivery board. Pure, unit-tested. */
function summariseDelivery(videos, todayStr = today()) {
  const weekEnd = new Date(new Date(todayStr).getTime() + 7 * 86400000).toISOString().slice(0, 10);
  const monthPrefix = todayStr.slice(0, 7);
  const s = { pending: 0, overdue: 0, dueThisWeek: 0, awaitingClient: 0, changesRequested: 0, deliveredThisMonth: 0 };
  for (const v of videos) {
    if (v.stage === 'delivered') {
      if ((v.delivery_date || '').startsWith(monthPrefix)) s.deliveredThisMonth += 1;
      continue;
    }
    s.pending += 1;
    if (v.stage === 'client_review') s.awaitingClient += 1;
    if (v.stage === 'changes_requested') s.changesRequested += 1;
    const due = v.expected_delivery_date;
    if (due && !FINISHED.includes(v.stage)) {
      if (due < todayStr) s.overdue += 1;
      else if (due <= weekEnd) s.dueThisWeek += 1;
    }
  }
  return s;
}

r.get('/summary', requirePerm('delivery', 'view'), asyncHandler(async (_req, res) => {
  const rows = unwrap(await db().from('videos').select('stage, expected_delivery_date, delivery_date'));
  res.json(summariseDelivery(rows));
}));

r.get('/', requirePerm('delivery', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('videos').select(SELECT, { count: 'exact' });
  for (const f of ['client_id', 'stage']) if (req.query[f]) q = q.eq(f, req.query[f]);
  if (req.query.overdue === '1') q = q.lt('expected_delivery_date', today()).not('stage', 'in', '(approved,delivered)');
  if (req.query.awaiting_client === '1') q = q.eq('stage', 'client_review');
  if (req.query.open === '1') q = q.neq('stage', 'delivered');
  if (req.query.coordinator_id) {
    const ids = unwrap(await db().from('video_assignments').select('video_id').eq('employee_id', req.query.coordinator_id).eq('role', 'coordinator')).map((x) => x.video_id);
    if (!ids.length) return res.json({ items: [], total: 0, page, pageSize });
    q = q.in('id', ids);
  }
  const term = String(req.query.search || '').trim().replace(/[,()%]/g, ' ');
  if (term) q = q.ilike('title', `%${term}%`);
  const { data, error, count } = await q.order('expected_delivery_date', { ascending: true, nullsFirst: false }).range(from, to);
  const items = unwrap({ data, error }).map((v) => ({ ...v, approval_status: approvalStatus(v.stage) }));
  res.json({ items, total: count ?? 0, page, pageSize });
}));

// Revision details: every time the client asked for changes, with the note.
r.get('/:id/revisions', requirePerm('delivery', 'view'), asyncHandler(async (req, res) => {
  res.json(unwrap(await db().from('video_status_history').select('id, note, created_at, by:users(email)').eq('video_id', req.params.id).eq('to_stage', 'changes_requested').order('created_at', { ascending: false })));
}));

module.exports = r;
module.exports.approvalStatus = approvalStatus;
module.exports.summariseDelivery = summariseDelivery;
