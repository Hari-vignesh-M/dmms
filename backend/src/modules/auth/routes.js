const express = require('express');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap } = require('../../lib/http');
const { serialize } = require('../../lib/permissions');
const { validate } = require('../../middleware/validate');
const { audit } = require('../../lib/audit');

const r = express.Router();

// Current user's profile + effective permissions. The app uses this to build its sidebar.
r.get('/me', asyncHandler(async (req, res) => {
  const { employee, perms } = req.auth;
  await db().from('users').update({ last_login_at: new Date().toISOString() }).eq('id', req.auth.userId);
  const full = unwrap(await db().from('employees')
    .select('*, department:departments(id,name), designation:designations(id,name), role:roles(id,name,is_super_admin)')
    .eq('id', employee.id).single());
  res.json({ employee: full, ...serialize(perms) });
}));

// Employees may update only a small, safe set of their own details.
const selfSchema = z.object({
  phone: z.string().trim().max(20).optional(),
  address: z.string().trim().max(500).optional(),
  emergency_contact_name: z.string().trim().max(120).optional(),
  emergency_contact_phone: z.string().trim().max(20).optional(),
}).strict();

r.patch('/me', validate(selfSchema), asyncHandler(async (req, res) => {
  const before = req.auth.employee;
  const row = unwrap(await db().from('employees').update(req.body).eq('id', before.id).select('*').single());
  await audit(req, { action: 'update_self', entity: 'employee', entityId: before.id, after: req.body });
  res.json(row);
}));

module.exports = r;
