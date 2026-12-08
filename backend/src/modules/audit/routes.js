const express = require('express');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');

const r = express.Router();

r.get('/', requirePerm('audit_logs', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('audit_logs').select('*', { count: 'exact' });
  if (req.query.entity) q = q.eq('entity', req.query.entity);
  if (req.query.action) q = q.eq('action', req.query.action);
  if (req.query.from) q = q.gte('created_at', req.query.from);
  if (req.query.to) q = q.lte('created_at', req.query.to);
  const term = String(req.query.search || '').trim().replace(/[,()%]/g, ' ');
  if (term) q = q.or(`actor_email.ilike.%${term}%,entity_id.ilike.%${term}%`);
  const { data, error, count } = await q.order('created_at', { ascending: false }).range(from, to);
  res.json({ items: unwrap({ data, error }), total: count ?? 0, page, pageSize });
}));

module.exports = r;
