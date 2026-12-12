const express = require('express');
const request = require('supertest');

// A tiny stand-in for the Supabase client: every query chain resolves to results[`${table}:${firstOp}`].
const mockResults = {};
const mockAdmin = { createUser: jest.fn(), inviteUserByEmail: jest.fn(), updateUserById: jest.fn(), deleteUser: jest.fn() };
const mockAuditRows = [];

jest.mock('../src/lib/supabase', () => ({
  db: () => ({
    auth: { admin: mockAdmin },
    from: (table) => {
      let firstOp;
      const chain = new Proxy({}, {
        get: (_t, prop) => {
          if (prop === 'then') return (resolve) => resolve(mockResults[`${table}:${firstOp}`] ?? { data: null, error: null });
          return (...args) => {
            firstOp = firstOp || prop;
            if (table === 'audit_logs' && prop === 'insert') mockAuditRows.push(args[0]);
            return chain;
          };
        },
      });
      return chain;
    },
  }),
}));

const router = require('../src/modules/employees/routes');
const { errorHandler } = require('../src/middleware/error');

const ROLE = '11111111-1111-4111-8111-111111111111';
const PW = 'Temp-pass-123';

function app(auth) {
  const a = express();
  a.use(express.json());
  a.use((req, _res, next) => { req.auth = auth; next(); });
  a.use('/employees', router);
  a.use(errorHandler);
  return a;
}
const superAdmin = { userId: 'u-admin', email: 'admin@x.com', perms: '*', employee: { id: 'e-admin' } };
const hrUser = { userId: 'u-hr', email: 'hr@x.com', perms: new Set(['employees:view', 'employees:create', 'employees:edit']), employee: { id: 'e-hr' } };

beforeEach(() => {
  jest.clearAllMocks();
  mockAuditRows.length = 0;
  for (const k of Object.keys(mockResults)) delete mockResults[k];
  jest.spyOn(console, 'error').mockImplementation(() => {});
  mockResults['roles:select'] = { data: { id: ROLE, is_super_admin: false }, error: null };
  mockResults['users:insert'] = { data: null, error: null };
  mockResults['employees:insert'] = { data: { id: 'e-new', full_name: 'New Person', email: 'new@x.com', reporting_manager_id: null }, error: null };
  mockAdmin.createUser.mockResolvedValue({ data: { user: { id: 'auth-1' } }, error: null });
  mockAdmin.inviteUserByEmail.mockResolvedValue({ data: { user: { id: 'auth-2' } }, error: null });
  mockAdmin.updateUserById.mockResolvedValue({ data: {}, error: null });
});

describe('create employee', () => {
  const body = { full_name: 'New Person', email: 'new@x.com', role_id: ROLE };

  test('with a temporary password the login is created directly, confirmed, and flagged for a password change', async () => {
    const res = await request(app(superAdmin)).post('/employees').send({ ...body, password: PW });
    expect(res.status).toBe(201);
    expect(mockAdmin.createUser).toHaveBeenCalledWith({ email: 'new@x.com', password: PW, email_confirm: true, user_metadata: { must_change_password: true } });
    expect(mockAdmin.inviteUserByEmail).not.toHaveBeenCalled();
  });

  test('without a password an invite email is sent as before', async () => {
    const res = await request(app(superAdmin)).post('/employees').send(body);
    expect(res.status).toBe(201);
    expect(mockAdmin.inviteUserByEmail).toHaveBeenCalledWith('new@x.com');
    expect(mockAdmin.createUser).not.toHaveBeenCalled();
  });

  test('rejects a password shorter than 8 characters', async () => {
    const res = await request(app(superAdmin)).post('/employees').send({ ...body, password: 'short' });
    expect(res.status).toBe(400);
    expect(mockAdmin.createUser).not.toHaveBeenCalled();
  });

  test('duplicate email is a 409', async () => {
    mockAdmin.createUser.mockResolvedValue({ data: null, error: { message: 'A user with this email address has already been registered' } });
    const res = await request(app(superAdmin)).post('/employees').send({ ...body, password: PW });
    expect(res.status).toBe(409);
  });

  test('the password never reaches the audit log', async () => {
    await request(app(superAdmin)).post('/employees').send({ ...body, password: PW });
    expect(JSON.stringify(mockAuditRows)).not.toContain(PW);
  });
});

describe('reset password', () => {
  const target = (isSuper) => ({ data: { id: 'e-2', user_id: 'auth-2', role: { is_super_admin: isSuper } }, error: null });

  test('sets the new password and flags it as temporary', async () => {
    mockResults['employees:select'] = target(false);
    const res = await request(app(hrUser)).post('/employees/e-2/reset-password').send({ password: PW });
    expect(res.status).toBe(200);
    expect(mockAdmin.updateUserById).toHaveBeenCalledWith('auth-2', { password: PW, user_metadata: { must_change_password: true } });
    expect(JSON.stringify(mockAuditRows)).not.toContain(PW);
    expect(mockAuditRows[0].action).toBe('reset_password');
  });

  test('a non-Super-Admin cannot reset a Super Admin password', async () => {
    mockResults['employees:select'] = target(true);
    const res = await request(app(hrUser)).post('/employees/e-2/reset-password').send({ password: PW });
    expect(res.status).toBe(403);
    expect(mockAdmin.updateUserById).not.toHaveBeenCalled();
  });

  test('a Super Admin can reset a Super Admin password', async () => {
    mockResults['employees:select'] = target(true);
    const res = await request(app(superAdmin)).post('/employees/e-2/reset-password').send({ password: PW });
    expect(res.status).toBe(200);
  });

  test('needs the employees:edit permission', async () => {
    const viewer = { userId: 'u-v', perms: new Set(['employees:view']), employee: { id: 'e-v' } };
    const res = await request(app(viewer)).post('/employees/e-2/reset-password').send({ password: PW });
    expect(res.status).toBe(403);
  });

  test('rejects a short password and unknown fields', async () => {
    mockResults['employees:select'] = target(false);
    expect((await request(app(hrUser)).post('/employees/e-2/reset-password').send({ password: 'abc' })).status).toBe(400);
    expect((await request(app(hrUser)).post('/employees/e-2/reset-password').send({ password: PW, extra: 1 })).status).toBe(400);
  });

  test('employee without a login is a 409', async () => {
    mockResults['employees:select'] = { data: { id: 'e-2', user_id: null, role: { is_super_admin: false } }, error: null };
    const res = await request(app(hrUser)).post('/employees/e-2/reset-password').send({ password: PW });
    expect(res.status).toBe(409);
  });
});
