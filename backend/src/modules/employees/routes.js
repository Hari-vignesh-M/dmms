const express = require('express');
const multer = require('multer');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams, HttpError } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { validate } = require('../../middleware/validate');
const { audit, redact } = require('../../lib/audit');
const { encrypt, last4 } = require('../../lib/crypto');

const r = express.Router();
const upload = multer({ storage: multer.memoryStorage(), limits: { fileSize: 3 * 1024 * 1024 } });

const SELECT = '*, department:departments(id,name), designation:designations(id,name), role:roles(id,name)';

/**
 * Adds `manager: {id, full_name} | null` to one row or a list. Done with a second query instead of a
 * PostgREST self-join embed, which fails with "Could not find a relationship between 'employees' and
 * 'employees'" on hosted Supabase.
 */
async function attachManagers(rows) {
  const list = (Array.isArray(rows) ? rows : [rows]).filter(Boolean);
  const ids = [...new Set(list.map((e) => e.reporting_manager_id).filter(Boolean))];
  const byId = {};
  if (ids.length) {
    for (const m of unwrap(await db().from('employees').select('id,full_name').in('id', ids))) byId[m.id] = m;
  }
  for (const e of list) e.manager = (e.reporting_manager_id && byId[e.reporting_manager_id]) || null;
  return rows;
}
const phone = z.string().trim().max(20).optional().nullable();
const uuid = z.string().uuid();

const base = {
  full_name: z.string().trim().min(2).max(120),
  phone,
  address: z.string().trim().max(500).optional().nullable(),
  date_of_joining: z.string().date().optional().nullable(),
  department_id: uuid.optional().nullable(),
  designation_id: uuid.optional().nullable(),
  role_id: uuid,
  reporting_manager_id: uuid.optional().nullable(),
  emergency_contact_name: z.string().trim().max(120).optional().nullable(),
  emergency_contact_phone: phone,
  employment_status: z.enum(['active', 'on_leave', 'probation', 'resigned', 'terminated', 'inactive']).optional(),
};
// Optional temporary password: when given, the login is created directly (no email is sent) and the
// employee must choose their own password at first sign-in. When omitted, an invite email is sent.
const tempPassword = z.string().min(8, 'Password must be at least 8 characters').max(72);
const createSchema = z.object({ ...base, email: z.string().trim().toLowerCase().email(), password: tempPassword.optional() });
const resetPasswordSchema = z.object({ password: tempPassword }).strict();
const updateSchema = z.object(base).partial().extend({ role_id: uuid.optional() }).strict();

const sensitiveSchema = z.object({
  basic_salary: z.number().min(0).max(100000000).optional(),
  bank_name: z.string().trim().max(120).optional().nullable(),
  account_holder: z.string().trim().max(120).optional().nullable(),
  account_number: z.string().trim().regex(/^\d{6,20}$/, 'Account number must be 6–20 digits').optional(),
  ifsc_code: z.string().trim().toUpperCase().regex(/^[A-Z]{4}0[A-Z0-9]{6}$/, 'Invalid IFSC code').optional().nullable(),
  branch: z.string().trim().max(120).optional().nullable(),
}).strict();

async function assertCanAssignRole(req, roleId) {
  const role = unwrap(await db().from('roles').select('id,is_super_admin').eq('id', roleId).maybeSingle(), 'Role not found');
  // Only a Super Admin may mint another Super Admin.
  if (role.is_super_admin && req.auth.perms !== '*') throw new HttpError(403, 'Only a Super Admin can assign the Super Admin role');
}

r.get('/', requirePerm('employees', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('employees').select(SELECT, { count: 'exact' });
  for (const f of ['department_id', 'role_id', 'employment_status']) if (req.query[f]) q = q.eq(f, req.query[f]);
  const term = String(req.query.search || '').trim().replace(/[,()%]/g, ' ');
  if (term) q = q.or(`full_name.ilike.%${term}%,email.ilike.%${term}%,employee_code.ilike.%${term}%,phone.ilike.%${term}%`);
  const { data, error, count } = await q.order('full_name').range(from, to);
  res.json({ items: await attachManagers(unwrap({ data, error })), total: count ?? 0, page, pageSize });
}));

r.get('/:id', requirePerm('employees', 'view'), asyncHandler(async (req, res) => {
  res.json(await attachManagers(unwrap(await db().from('employees').select(SELECT).eq('id', req.params.id).maybeSingle(), 'Employee not found')));
}));

function loginError(error) {
  const msg = error.message || '';
  if (/already|registered/i.test(msg)) return new HttpError(409, 'An account with this email already exists');
  if (/password/i.test(msg)) return new HttpError(400, msg);
  return new HttpError(502, `Could not create login: ${msg}`);
}

// Create employee + their Supabase login. With a temporary password the login is created directly
// (no email); without one an invite email is sent.
r.post('/', requirePerm('employees', 'create'), validate(createSchema), asyncHandler(async (req, res) => {
  await assertCanAssignRole(req, req.body.role_id);
  const { email, password, ...rest } = req.body;

  const made = password
    ? await db().auth.admin.createUser({ email, password, email_confirm: true, user_metadata: { must_change_password: true } })
    : await db().auth.admin.inviteUserByEmail(email);
  if (made.error) throw loginError(made.error);
  const authId = made.data.user.id;
  try {
    unwrap(await db().from('users').insert({ id: authId, email }));
    const emp = unwrap(await db().from('employees').insert({ ...rest, email, user_id: authId }).select(SELECT).single());
    await audit(req, { action: 'create', entity: 'employee', entityId: emp.id, after: emp });
    res.status(201).json(await attachManagers(emp));
  } catch (e) {
    await db().auth.admin.deleteUser(authId); // roll back the orphan login
    throw e;
  }
}));

r.put('/:id', requirePerm('employees', 'edit'), validate(updateSchema), asyncHandler(async (req, res) => {
  const before = unwrap(await db().from('employees').select('*').eq('id', req.params.id).maybeSingle(), 'Employee not found');
  if (req.body.role_id && req.body.role_id !== before.role_id) {
    await assertCanAssignRole(req, req.body.role_id);
    if (req.params.id === req.auth.employee.id && req.auth.perms !== '*') throw new HttpError(403, 'You cannot change your own role');
  }
  if (req.body.reporting_manager_id === req.params.id) throw new HttpError(400, 'An employee cannot report to themselves');
  const row = unwrap(await db().from('employees').update(req.body).eq('id', req.params.id).select(SELECT).single());
  await audit(req, { action: 'update', entity: 'employee', entityId: row.id, before, after: row });
  res.json(await attachManagers(row));
}));

async function setActive(req, res, active) {
  if (req.params.id === req.auth.employee.id) throw new HttpError(400, 'You cannot deactivate your own account');
  const emp = unwrap(await db().from('employees').select('id,user_id,employment_status').eq('id', req.params.id).maybeSingle(), 'Employee not found');
  const status = active ? 'active' : 'inactive';
  unwrap(await db().from('employees').update({ employment_status: status }).eq('id', emp.id));
  if (emp.user_id) {
    unwrap(await db().from('users').update({ is_active: active }).eq('id', emp.user_id));
    // Ban/unban at the auth layer so existing refresh tokens stop working.
    await db().auth.admin.updateUserById(emp.user_id, { ban_duration: active ? 'none' : '876000h' });
  }
  await audit(req, { action: active ? 'reactivate' : 'deactivate', entity: 'employee', entityId: emp.id, before: { status: emp.employment_status }, after: { status } });
  res.json({ id: emp.id, employment_status: status });
}
// Admin sets a new temporary password (no email needed). The employee must change it at next sign-in.
r.post('/:id/reset-password', requirePerm('employees', 'edit'), validate(resetPasswordSchema), asyncHandler(async (req, res) => {
  const emp = unwrap(await db().from('employees').select('id,user_id,role:roles(is_super_admin)').eq('id', req.params.id).maybeSingle(), 'Employee not found');
  if (!emp.user_id) throw new HttpError(409, 'This employee has no login');
  // Otherwise anyone with employees:edit could take over the owner account.
  if (emp.role?.is_super_admin && req.auth.perms !== '*') throw new HttpError(403, 'Only a Super Admin can reset a Super Admin password');
  const upd = await db().auth.admin.updateUserById(emp.user_id, { password: req.body.password, user_metadata: { must_change_password: true } });
  if (upd.error) throw loginError(upd.error);
  await audit(req, { action: 'reset_password', entity: 'employee', entityId: emp.id }); // never log the password itself
  res.json({ ok: true });
}));

r.post('/:id/deactivate', requirePerm('employees', 'edit'), asyncHandler((req, res) => setActive(req, res, false)));
r.post('/:id/reactivate', requirePerm('employees', 'edit'), asyncHandler((req, res) => setActive(req, res, true)));

// Profile photo (private bucket; clients get short-lived signed URLs).
r.post('/:id/photo', requirePerm('employees', 'edit'), upload.single('file'), asyncHandler(async (req, res) => {
  if (!req.file) throw new HttpError(400, 'No file uploaded');
  if (!/^image\/(png|jpe?g|webp)$/.test(req.file.mimetype)) throw new HttpError(400, 'Only PNG, JPEG or WebP images are allowed');
  const ext = req.file.mimetype.split('/')[1].replace('jpeg', 'jpg');
  const path = `${req.params.id}/${Date.now()}.${ext}`;
  const up = await db().storage.from('employee-photos').upload(path, req.file.buffer, { contentType: req.file.mimetype });
  if (up.error) throw new HttpError(502, up.error.message);
  unwrap(await db().from('employees').update({ profile_photo_path: path }).eq('id', req.params.id));
  await audit(req, { action: 'update_photo', entity: 'employee', entityId: req.params.id });
  res.json({ path });
}));

r.get('/:id/photo-url', requirePerm('employees', 'view'), asyncHandler(async (req, res) => {
  const emp = unwrap(await db().from('employees').select('profile_photo_path').eq('id', req.params.id).maybeSingle(), 'Employee not found');
  if (!emp.profile_photo_path) return res.json({ url: null });
  const s = await db().storage.from('employee-photos').createSignedUrl(emp.profile_photo_path, 3600);
  res.json({ url: s.data?.signedUrl ?? null });
}));

// Salary + bank details: separate permission, masked account number, audited reads.
r.get('/:id/sensitive', requirePerm('employee_sensitive', 'view'), asyncHandler(async (req, res) => {
  const [sal, bank] = await Promise.all([
    db().from('employee_salary').select('basic_salary, effective_from').eq('employee_id', req.params.id).order('effective_from', { ascending: false }).limit(1).maybeSingle(),
    db().from('employee_bank_details').select('bank_name, account_holder, account_last4, ifsc_code, branch').eq('employee_id', req.params.id).maybeSingle(),
  ]);
  await audit(req, { action: 'view_sensitive', entity: 'employee', entityId: req.params.id });
  res.json({
    basic_salary: unwrap(sal)?.basic_salary ?? null,
    bank: unwrap(bank) ? { ...bank.data, account_number_masked: bank.data.account_last4 ? `••••${bank.data.account_last4}` : null } : null,
  });
}));

r.put('/:id/sensitive', requirePerm('employee_sensitive', 'edit'), validate(sensitiveSchema), asyncHandler(async (req, res) => {
  const { basic_salary, account_number, ...bank } = req.body;
  unwrap(await db().from('employees').select('id').eq('id', req.params.id).maybeSingle(), 'Employee not found');
  if (basic_salary !== undefined) {
    unwrap(await db().from('employee_salary').insert({ employee_id: req.params.id, basic_salary, created_by: req.auth.userId }));
  }
  if (account_number || Object.keys(bank).length) {
    const row = { employee_id: req.params.id, ...bank };
    if (account_number) { row.account_number_enc = encrypt(account_number); row.account_last4 = last4(account_number); }
    unwrap(await db().from('employee_bank_details').upsert(row, { onConflict: 'employee_id' }));
  }
  await audit(req, { action: 'update_sensitive', entity: 'employee', entityId: req.params.id, after: redact({ basic_salary, ...bank, account_number }) });
  res.json({ ok: true });
}));

module.exports = r;
