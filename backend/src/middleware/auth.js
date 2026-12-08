const { db } = require('../lib/supabase');
const { HttpError, asyncHandler } = require('../lib/http');
const { resolvePermissions } = require('../lib/permissions');

/** Load the employee + effective permissions for an auth user id. */
async function loadContext(userId) {
  const { data: emp, error } = await db()
    .from('employees')
    .select('id, employee_code, full_name, email, employment_status, department_id, designation_id, role_id, reporting_manager_id, profile_photo_path, role:roles(id, name, is_super_admin), user:users(is_active)')
    .eq('user_id', userId)
    .maybeSingle();
  if (error) throw new HttpError(500, error.message);
  if (!emp) throw new HttpError(403, 'No employee profile is linked to this account');
  if (emp.user?.is_active === false || ['resigned', 'terminated', 'inactive'].includes(emp.employment_status)) {
    throw new HttpError(403, 'This account is deactivated');
  }

  const key = (p) => `${p.modules.key}:${p.action}`;
  const [{ data: rp, error: e1 }, { data: ep, error: e2 }] = await Promise.all([
    db().from('role_permissions').select('permissions(action, modules(key))').eq('role_id', emp.role_id),
    db().from('employee_permissions').select('granted, permissions(action, modules(key))').eq('employee_id', emp.id),
  ]);
  if (e1 || e2) throw new HttpError(500, (e1 || e2).message);

  const flat = (row) => ({ action: row.permissions.action, modules: row.permissions.modules });
  const perms = resolvePermissions({
    isSuperAdmin: emp.role.is_super_admin,
    rolePerms: rp.map((r) => key(flat(r))),
    overrides: ep.map((r) => ({ key: key(flat(r)), granted: r.granted })),
  });
  return { employee: emp, perms };
}

/** Verifies the Supabase JWT and attaches req.auth. */
const authenticate = asyncHandler(async (req, _res, next) => {
  const header = req.headers.authorization || '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : null;
  if (!token) throw new HttpError(401, 'Missing bearer token');
  const { data, error } = await db().auth.getUser(token);
  if (error || !data?.user) throw new HttpError(401, 'Invalid or expired session');
  const ctx = await loadContext(data.user.id);
  req.auth = { userId: data.user.id, email: data.user.email, ...ctx };
  next();
});

module.exports = { authenticate, loadContext };
