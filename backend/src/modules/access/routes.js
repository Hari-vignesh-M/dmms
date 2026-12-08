const express = require('express');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, HttpError } = require('../../lib/http');
const { requirePerm, requireAny } = require('../../middleware/authorize');
const { validate } = require('../../middleware/validate');
const { audit } = require('../../lib/audit');
const { ACTIONS } = require('../../lib/permissions');

const r = express.Router();

const keyRe = /^[a-z_]+:(view|create|edit|delete|approve|export|assign)$/;
const roleSchema = z.object({ name: z.string().trim().min(2).max(60), description: z.string().trim().max(300).optional().nullable() });

/** "module:action" → permission id map */
async function permissionIdMap() {
  const rows = unwrap(await db().from('permissions').select('id, action, modules(key)'));
  return new Map(rows.map((p) => [`${p.modules.key}:${p.action}`, p.id]));
}

// Modules with the actions available for each (drives the permission matrix UI).
r.get('/modules', requireAny(['roles_permissions', 'view']), asyncHandler(async (_req, res) => {
  const mods = unwrap(await db().from('modules').select('id, key, name, sort_order').order('sort_order'));
  res.json({ actions: ACTIONS, modules: mods });
}));

r.get('/roles', requireAny(['roles_permissions', 'view'], ['employees', 'view']), asyncHandler(async (_req, res) => {
  res.json(unwrap(await db().from('roles').select('*').order('name')));
}));

r.post('/roles', requirePerm('roles_permissions', 'create'), validate(roleSchema), asyncHandler(async (req, res) => {
  const row = unwrap(await db().from('roles').insert(req.body).select().single());
  await audit(req, { action: 'create', entity: 'role', entityId: row.id, after: row });
  res.status(201).json(row);
}));

r.put('/roles/:id', requirePerm('roles_permissions', 'edit'), validate(roleSchema), asyncHandler(async (req, res) => {
  const before = unwrap(await db().from('roles').select('*').eq('id', req.params.id).maybeSingle(), 'Role not found');
  if (before.is_super_admin) throw new HttpError(400, 'The Super Admin role cannot be modified');
  const row = unwrap(await db().from('roles').update(req.body).eq('id', req.params.id).select().single());
  await audit(req, { action: 'update', entity: 'role', entityId: row.id, before, after: row });
  res.json(row);
}));

r.delete('/roles/:id', requirePerm('roles_permissions', 'delete'), asyncHandler(async (req, res) => {
  const before = unwrap(await db().from('roles').select('*').eq('id', req.params.id).maybeSingle(), 'Role not found');
  if (before.is_system) throw new HttpError(400, 'System roles cannot be deleted');
  const { count } = await db().from('employees').select('id', { count: 'exact', head: true }).eq('role_id', req.params.id);
  if (count > 0) throw new HttpError(409, `${count} employee(s) still use this role`);
  unwrap(await db().from('roles').delete().eq('id', req.params.id));
  await audit(req, { action: 'delete', entity: 'role', entityId: req.params.id, before });
  res.status(204).end();
}));

r.get('/roles/:id/permissions', requirePerm('roles_permissions', 'view'), asyncHandler(async (req, res) => {
  const rows = unwrap(await db().from('role_permissions').select('permissions(action, modules(key))').eq('role_id', req.params.id));
  res.json({ permissions: rows.map((x) => `${x.permissions.modules.key}:${x.permissions.action}`).sort() });
}));

const permsBody = z.object({ permissions: z.array(z.string().regex(keyRe)) });

// Replace a role's permission set.
r.put('/roles/:id/permissions', requirePerm('roles_permissions', 'assign'), validate(permsBody), asyncHandler(async (req, res) => {
  const role = unwrap(await db().from('roles').select('*').eq('id', req.params.id).maybeSingle(), 'Role not found');
  if (role.is_super_admin) throw new HttpError(400, 'The Super Admin role always has full access');
  const ids = await permissionIdMap();
  const unknown = req.body.permissions.filter((k) => !ids.has(k));
  if (unknown.length) throw new HttpError(400, `Unknown permission(s): ${unknown.join(', ')}`);

  const before = unwrap(await db().from('role_permissions').select('permission_id').eq('role_id', role.id));
  unwrap(await db().from('role_permissions').delete().eq('role_id', role.id));
  const rows = [...new Set(req.body.permissions)].map((k) => ({ role_id: role.id, permission_id: ids.get(k) }));
  if (rows.length) unwrap(await db().from('role_permissions').insert(rows));
  await audit(req, { action: 'set_permissions', entity: 'role', entityId: role.id, before: { count: before.length }, after: { permissions: req.body.permissions } });
  res.json({ permissions: req.body.permissions.sort() });
}));

// Per-employee overrides on top of the role.
r.get('/employees/:id/permissions', requirePerm('roles_permissions', 'view'), asyncHandler(async (req, res) => {
  const rows = unwrap(await db().from('employee_permissions').select('granted, permissions(action, modules(key))').eq('employee_id', req.params.id));
  res.json({ overrides: rows.map((x) => ({ key: `${x.permissions.modules.key}:${x.permissions.action}`, granted: x.granted })) });
}));

const overridesBody = z.object({ overrides: z.array(z.object({ key: z.string().regex(keyRe), granted: z.boolean() })) });

r.put('/employees/:id/permissions', requirePerm('roles_permissions', 'assign'), validate(overridesBody), asyncHandler(async (req, res) => {
  const ids = await permissionIdMap();
  const unknown = req.body.overrides.filter((o) => !ids.has(o.key));
  if (unknown.length) throw new HttpError(400, 'Unknown permission in overrides');
  unwrap(await db().from('employees').select('id').eq('id', req.params.id).maybeSingle(), 'Employee not found');
  unwrap(await db().from('employee_permissions').delete().eq('employee_id', req.params.id));
  const rows = req.body.overrides.map((o) => ({ employee_id: req.params.id, permission_id: ids.get(o.key), granted: o.granted }));
  if (rows.length) unwrap(await db().from('employee_permissions').insert(rows));
  await audit(req, { action: 'set_overrides', entity: 'employee', entityId: req.params.id, after: { overrides: req.body.overrides } });
  res.json({ overrides: req.body.overrides });
}));

module.exports = r;
