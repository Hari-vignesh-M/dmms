/// Fixed ids shared by all demo seed data so tables can reference each other.
class D {
  D._();
  // roles
  static const roleSuper = 'role-super', roleCoordinator = 'role-coord', roleEditor = 'role-editor', roleCameraman = 'role-cam', roleMeta = 'role-meta', roleAccounts = 'role-acc';
  // departments
  static const depAdmin = 'dep-admin', depProduction = 'dep-prod', depEditing = 'dep-edit', depMarketing = 'dep-mkt', depAccounts = 'dep-acc';
  // employees (e1 is the signed-in demo Super Admin)
  static const e1 = 'emp-1', e2 = 'emp-2', e3 = 'emp-3', e4 = 'emp-4', e5 = 'emp-5', e6 = 'emp-6', e7 = 'emp-7', e8 = 'emp-8';
  static const employees = [e1, e2, e3, e4, e5, e6, e7, e8];
  // clients
  static const c1 = 'cli-1', c2 = 'cli-2', c3 = 'cli-3', c4 = 'cli-4', c5 = 'cli-5';
  static const clients = [c1, c2, c3, c4, c5];
}
