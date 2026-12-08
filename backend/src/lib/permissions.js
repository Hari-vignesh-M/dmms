/**
 * Pure permission resolution (unit-tested).
 * effective = (role grants + employee extra grants) minus employee explicit revokes.
 * Super Admin bypasses everything.
 */
const ACTIONS = ['view', 'create', 'edit', 'delete', 'approve', 'export', 'assign'];

/**
 * @param {{isSuperAdmin:boolean, rolePerms:string[], overrides:{key:string, granted:boolean}[]}} input
 * keys are "module:action"
 * @returns {Set<string>|'*'}
 */
function resolvePermissions({ isSuperAdmin, rolePerms = [], overrides = [] }) {
  if (isSuperAdmin) return '*';
  const set = new Set(rolePerms);
  for (const o of overrides) {
    if (o.granted) set.add(o.key);
    else set.delete(o.key);
  }
  return set;
}

function can(perms, module, action) {
  if (perms === '*') return true;
  return perms.has(`${module}:${action}`);
}

function serialize(perms) {
  return perms === '*' ? { superAdmin: true, permissions: [] } : { superAdmin: false, permissions: [...perms].sort() };
}

module.exports = { ACTIONS, resolvePermissions, can, serialize };
