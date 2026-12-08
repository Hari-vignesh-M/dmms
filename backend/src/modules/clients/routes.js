const express = require('express');
const multer = require('multer');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams, HttpError } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { validate } = require('../../middleware/validate');
const { audit } = require('../../lib/audit');

const r = express.Router();
const upload = multer({ storage: multer.memoryStorage(), limits: { fileSize: 10 * 1024 * 1024 } });

const SELECT = '*, coordinator:employees!clients_coordinator_id_fkey(id,full_name)';
const txt = (n) => z.string().trim().max(n).optional().nullable();
const money = z.number().min(0).max(1e9);

const baseShape = {
  business_name: z.string().trim().min(2).max(160),
  contact_person: txt(120),
  phone: txt(20),
  whatsapp: txt(20),
  email: z.string().trim().email().optional().nullable().or(z.literal('').transform(() => null)),
  instagram: txt(200),
  facebook: txt(200),
  business_category: txt(80),
  project_start_date: z.string().date().optional().nullable(),
  project_end_date: z.string().date().optional().nullable(),
  coordinator_id: z.string().uuid().optional().nullable(),
  monthly_package_amount: money.optional(),
  payment_frequency: z.enum(['monthly', 'weekly', 'custom']).optional(),
  videos_per_month: z.number().int().min(0).max(1000).optional(),
  videos_per_week: z.number().int().min(0).max(250).optional(),
  payment_due_day: z.number().int().min(1).max(31).optional().nullable(),
  collected_amount: money.optional(),
  status: z.enum(['lead', 'active', 'paused', 'completed', 'cancelled']).optional(),
  notes: txt(2000),
};
const dateOrder = (v) => !v.project_start_date || !v.project_end_date || v.project_end_date >= v.project_start_date;
const createSchema = z.object(baseShape).refine(dateOrder, { message: 'End date must be on or after start date', path: ['project_end_date'] });
const updateSchema = z.object(baseShape).partial().strict().refine(dateOrder, { message: 'End date must be on or after start date', path: ['project_end_date'] });

/** pending = package − collected (until invoices take over in the accounts phase). */
function withPending(body, existing = {}) {
  const pkg = body.monthly_package_amount ?? existing.monthly_package_amount;
  const col = body.collected_amount ?? existing.collected_amount;
  if (pkg === undefined || col === undefined) return body;
  return { ...body, pending_amount: Math.max(Number(pkg) - Number(col), 0) };
}

r.get('/', requirePerm('clients', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('clients').select(SELECT, { count: 'exact' });
  for (const f of ['status', 'coordinator_id', 'payment_frequency', 'business_category']) if (req.query[f]) q = q.eq(f, req.query[f]);
  const term = String(req.query.search || '').trim().replace(/[,()%]/g, ' ');
  if (term) q = q.or(`business_name.ilike.%${term}%,contact_person.ilike.%${term}%,client_code.ilike.%${term}%,phone.ilike.%${term}%`);
  const { data, error, count } = await q.order('created_at', { ascending: false }).range(from, to);
  res.json({ items: unwrap({ data, error }), total: count ?? 0, page, pageSize });
}));

r.get('/:id', requirePerm('clients', 'view'), asyncHandler(async (req, res) => {
  res.json(unwrap(await db().from('clients').select(SELECT).eq('id', req.params.id).maybeSingle(), 'Client not found'));
}));

r.post('/', requirePerm('clients', 'create'), validate(createSchema), asyncHandler(async (req, res) => {
  const row = unwrap(await db().from('clients').insert({ ...withPending(req.body), created_by: req.auth.userId }).select(SELECT).single());
  if (row.coordinator_id) {
    await db().from('client_team_assignments').upsert({ client_id: row.id, employee_id: row.coordinator_id, team: 'coordinator' }, { onConflict: 'client_id,employee_id,team' });
  }
  await audit(req, { action: 'create', entity: 'client', entityId: row.id, after: row });
  res.status(201).json(row);
}));

r.put('/:id', requirePerm('clients', 'edit'), validate(updateSchema), asyncHandler(async (req, res) => {
  const before = unwrap(await db().from('clients').select('*').eq('id', req.params.id).maybeSingle(), 'Client not found');
  const row = unwrap(await db().from('clients').update(withPending(req.body, before)).eq('id', req.params.id).select(SELECT).single());
  await audit(req, { action: 'update', entity: 'client', entityId: row.id, before, after: row });
  res.json(row);
}));

r.delete('/:id', requirePerm('clients', 'delete'), asyncHandler(async (req, res) => {
  const before = unwrap(await db().from('clients').select('*').eq('id', req.params.id).maybeSingle(), 'Client not found');
  unwrap(await db().from('clients').delete().eq('id', req.params.id));
  await audit(req, { action: 'delete', entity: 'client', entityId: req.params.id, before });
  res.status(204).end();
}));

// ── Team assignments: many employees across the four teams ──
r.get('/:id/assignments', requirePerm('clients', 'view'), asyncHandler(async (req, res) => {
  res.json(unwrap(await db().from('client_team_assignments')
    .select('id, team, assigned_at, employee:employees(id, full_name, employee_code, department:departments(name))')
    .eq('client_id', req.params.id).order('team')));
}));

const assignSchema = z.object({
  assignments: z.array(z.object({ employee_id: z.string().uuid(), team: z.enum(['coordinator', 'editing', 'cameraman', 'meta']) })).max(200),
});

r.put('/:id/assignments', requirePerm('clients', 'assign'), validate(assignSchema), asyncHandler(async (req, res) => {
  unwrap(await db().from('clients').select('id').eq('id', req.params.id).maybeSingle(), 'Client not found');
  const seen = new Set();
  const rows = req.body.assignments.filter((a) => { const k = `${a.employee_id}:${a.team}`; if (seen.has(k)) return false; seen.add(k); return true; })
    .map((a) => ({ ...a, client_id: req.params.id }));
  unwrap(await db().from('client_team_assignments').delete().eq('client_id', req.params.id));
  if (rows.length) unwrap(await db().from('client_team_assignments').insert(rows));
  const coordinator = rows.find((a) => a.team === 'coordinator');
  unwrap(await db().from('clients').update({ coordinator_id: coordinator ? coordinator.employee_id : null }).eq('id', req.params.id));
  await audit(req, { action: 'set_assignments', entity: 'client', entityId: req.params.id, after: { assignments: rows.length } });
  res.json({ count: rows.length });
}));

// ── Attachments (private bucket, signed URLs) ──
r.get('/:id/attachments', requirePerm('clients', 'view'), asyncHandler(async (req, res) => {
  const rows = unwrap(await db().from('client_attachments').select('id, file_name, storage_path, created_at').eq('client_id', req.params.id).order('created_at', { ascending: false }));
  const out = await Promise.all(rows.map(async (a) => {
    const s = await db().storage.from('client-files').createSignedUrl(a.storage_path, 3600);
    return { id: a.id, file_name: a.file_name, created_at: a.created_at, url: s.data?.signedUrl ?? null };
  }));
  res.json(out);
}));

r.post('/:id/attachments', requirePerm('clients', 'edit'), upload.single('file'), asyncHandler(async (req, res) => {
  if (!req.file) throw new HttpError(400, 'No file uploaded');
  const safe = req.file.originalname.replace(/[^\w.\- ]/g, '_').slice(0, 120);
  const path = `${req.params.id}/${Date.now()}-${safe}`;
  const up = await db().storage.from('client-files').upload(path, req.file.buffer, { contentType: req.file.mimetype });
  if (up.error) throw new HttpError(502, up.error.message);
  const row = unwrap(await db().from('client_attachments').insert({ client_id: req.params.id, file_name: safe, storage_path: path, uploaded_by: req.auth.userId }).select('id, file_name, created_at').single());
  await audit(req, { action: 'add_attachment', entity: 'client', entityId: req.params.id, after: { file: safe } });
  res.status(201).json(row);
}));

r.delete('/:id/attachments/:attId', requirePerm('clients', 'edit'), asyncHandler(async (req, res) => {
  const a = unwrap(await db().from('client_attachments').select('*').eq('id', req.params.attId).eq('client_id', req.params.id).maybeSingle(), 'Attachment not found');
  await db().storage.from('client-files').remove([a.storage_path]);
  unwrap(await db().from('client_attachments').delete().eq('id', a.id));
  await audit(req, { action: 'remove_attachment', entity: 'client', entityId: req.params.id, before: { file: a.file_name } });
  res.status(204).end();
}));

module.exports = r;
