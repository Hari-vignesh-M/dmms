const express = require('express');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { crudRouter } = require('../../lib/crud');

const r = express.Router();
const SELECT = '*, client:clients(id,business_name)';
const date = z.string().date().optional().nullable();

const schema = z.object({
  client_id: z.string().uuid(),
  name: z.string().trim().min(2).max(160),
  period_start: date,
  period_end: date,
  videos_planned: z.number().int().min(0).max(1000).optional(),
  status: z.enum(['active', 'on_hold', 'completed', 'cancelled']).optional(),
}).refine((v) => !v.period_start || !v.period_end || v.period_end >= v.period_start, { message: 'End date must be on or after start date', path: ['period_end'] });

// List with live video counts so the UI can show progress per project.
r.get('/', requirePerm('projects', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('client_projects').select(SELECT, { count: 'exact' });
  for (const f of ['client_id', 'status']) if (req.query[f]) q = q.eq(f, req.query[f]);
  const term = String(req.query.search || '').trim().replace(/[,()%]/g, ' ');
  if (term) q = q.ilike('name', `%${term}%`);
  const { data, error, count } = await q.order('created_at', { ascending: false }).range(from, to);
  const items = unwrap({ data, error });
  if (items.length) {
    const vids = unwrap(await db().from('videos').select('project_id, stage').in('project_id', items.map((p) => p.id)));
    for (const p of items) {
      const mine = vids.filter((v) => v.project_id === p.id);
      const done = mine.filter((v) => ['approved', 'delivered'].includes(v.stage)).length;
      p.videos_total = mine.length;
      p.videos_completed = done;
      p.videos_pending = mine.length - done;
    }
  }
  res.json({ items, total: count ?? 0, page, pageSize });
}));

r.use('/', crudRouter({ table: 'client_projects', module: 'projects', entity: 'project', select: SELECT, createSchema: schema, updateSchema: schema }));

module.exports = r;
