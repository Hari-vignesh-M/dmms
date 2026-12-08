const express = require('express');
const { db } = require('./supabase');
const { asyncHandler, unwrap, pageParams } = require('./http');
const { requirePerm } = require('../middleware/authorize');
const { validate } = require('../middleware/validate');
const { audit, redact } = require('./audit');

/**
 * Builds a permission-guarded CRUD router.
 * opts: { table, module, entity, select, createSchema, updateSchema,
 *         searchCols[], filters[] (query params that map to equal-columns), orderBy, ascending }
 */
function crudRouter(opts) {
  const r = express.Router();
  const { table, module, entity, select = '*', createSchema, updateSchema, searchCols = [], filters = [] } = opts;

  r.get('/', requirePerm(module, 'view'), asyncHandler(async (req, res) => {
    const { page, pageSize, from, to } = pageParams(req.query);
    let q = db().from(table).select(select, { count: 'exact' });
    for (const f of filters) if (req.query[f] !== undefined && req.query[f] !== '') q = q.eq(f, req.query[f]);
    const term = String(req.query.search || '').trim().replace(/[,()%]/g, ' ');
    if (term && searchCols.length) q = q.or(searchCols.map((c) => `${c}.ilike.%${term}%`).join(','));
    q = q.order(opts.orderBy || 'created_at', { ascending: opts.ascending ?? false }).range(from, to);
    const { data, error, count } = await q;
    res.json({ items: unwrap({ data, error }), total: count ?? 0, page, pageSize });
  }));

  r.get('/:id', requirePerm(module, 'view'), asyncHandler(async (req, res) => {
    res.json(unwrap(await db().from(table).select(select).eq('id', req.params.id).maybeSingle(), `${entity} not found`));
  }));

  r.post('/', requirePerm(module, 'create'), validate(createSchema), asyncHandler(async (req, res) => {
    const row = unwrap(await db().from(table).insert(req.body).select(select).single());
    await audit(req, { action: 'create', entity, entityId: row.id, after: redact(row) });
    res.status(201).json(row);
  }));

  r.put('/:id', requirePerm(module, 'edit'), validate(updateSchema || createSchema), asyncHandler(async (req, res) => {
    const before = unwrap(await db().from(table).select('*').eq('id', req.params.id).maybeSingle(), `${entity} not found`);
    const row = unwrap(await db().from(table).update(req.body).eq('id', req.params.id).select(select).single());
    await audit(req, { action: 'update', entity, entityId: row.id, before: redact(before), after: redact(row) });
    res.json(row);
  }));

  r.delete('/:id', requirePerm(module, 'delete'), asyncHandler(async (req, res) => {
    const before = unwrap(await db().from(table).select('*').eq('id', req.params.id).maybeSingle(), `${entity} not found`);
    unwrap(await db().from(table).delete().eq('id', req.params.id));
    await audit(req, { action: 'delete', entity, entityId: req.params.id, before: redact(before) });
    res.status(204).end();
  }));

  return r;
}

module.exports = { crudRouter };
