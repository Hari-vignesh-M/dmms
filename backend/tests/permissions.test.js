const { resolvePermissions, can, serialize } = require('../src/lib/permissions');
const { requirePerm } = require('../src/middleware/authorize');

describe('resolvePermissions', () => {
  test('super admin gets everything', () => {
    const p = resolvePermissions({ isSuperAdmin: true });
    expect(can(p, 'payroll', 'delete')).toBe(true);
  });

  test('role permissions apply', () => {
    const p = resolvePermissions({ isSuperAdmin: false, rolePerms: ['clients:view', 'clients:edit'] });
    expect(can(p, 'clients', 'view')).toBe(true);
    expect(can(p, 'clients', 'delete')).toBe(false);
  });

  test('employee grant adds, revoke removes', () => {
    const p = resolvePermissions({
      isSuperAdmin: false,
      rolePerms: ['clients:view', 'clients:edit'],
      overrides: [{ key: 'accounts:view', granted: true }, { key: 'clients:edit', granted: false }],
    });
    expect(can(p, 'accounts', 'view')).toBe(true);
    expect(can(p, 'clients', 'edit')).toBe(false);
    expect(can(p, 'clients', 'view')).toBe(true);
  });

  test('serialize output', () => {
    expect(serialize('*').superAdmin).toBe(true);
    expect(serialize(new Set(['b:view', 'a:view'])).permissions).toEqual(['a:view', 'b:view']);
  });
});

describe('requirePerm middleware', () => {
  const run = (auth, mod, act) => {
    let err;
    requirePerm(mod, act)({ auth }, {}, (e) => { err = e; });
    return err;
  };
  test('allows with permission', () => {
    expect(run({ perms: new Set(['clients:view']) }, 'clients', 'view')).toBeUndefined();
  });
  test('403 without permission', () => {
    expect(run({ perms: new Set() }, 'clients', 'view').status).toBe(403);
  });
  test('403 when unauthenticated', () => {
    expect(run(undefined, 'clients', 'view').status).toBe(403);
  });
});
