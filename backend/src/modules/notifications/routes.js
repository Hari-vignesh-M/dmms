const express = require('express');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');

const r = express.Router();
// Every query is scoped to the signed-in user; there is no way to read someone else's notifications.
const mine = (req) => req.auth.userId;

r.get('/', requirePerm('notifications', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('notifications').select('*', { count: 'exact' }).eq('user_id', mine(req));
  if (req.query.unread === '1') q = q.eq('is_read', false);
  const { data, error, count } = await q.order('created_at', { ascending: false }).range(from, to);
  res.json({ items: unwrap({ data, error }), total: count ?? 0, page, pageSize });
}));

r.get('/unread-count', requirePerm('notifications', 'view'), asyncHandler(async (req, res) => {
  const { count } = await db().from('notifications').select('id', { count: 'exact', head: true }).eq('user_id', mine(req)).eq('is_read', false);
  res.json({ count: count ?? 0 });
}));

r.post('/read-all', requirePerm('notifications', 'view'), asyncHandler(async (req, res) => {
  unwrap(await db().from('notifications').update({ is_read: true }).eq('user_id', mine(req)).eq('is_read', false));
  res.json({ ok: true });
}));

r.patch('/:id/read', requirePerm('notifications', 'view'), asyncHandler(async (req, res) => {
  const row = unwrap(await db().from('notifications').update({ is_read: true }).eq('id', req.params.id).eq('user_id', mine(req)).select('id').maybeSingle(), 'Notification not found');
  res.json(row);
}));

module.exports = r;
