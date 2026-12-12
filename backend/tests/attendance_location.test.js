const express = require('express');
const request = require('supertest');

// Stand-in for the Supabase client: every query chain resolves to results[`${table}:${firstOp}`].
const mockResults = {};
const mockWrites = [];

jest.mock('../src/lib/supabase', () => ({
  db: () => ({
    from: (table) => {
      let firstOp;
      const chain = new Proxy({}, {
        get: (_t, prop) => {
          if (prop === 'then') return (resolve) => resolve(mockResults[`${table}:${firstOp}`] ?? { data: null, error: null });
          return (...args) => {
            firstOp = firstOp || prop;
            if (table === 'attendance' && (prop === 'insert' || prop === 'update')) mockWrites.push({ op: prop, values: args[0] });
            return chain;
          };
        },
      });
      return chain;
    },
  }),
}));

const router = require('../src/modules/attendance/routes');
const { errorHandler } = require('../src/middleware/error');

const auth = { userId: 'u1', email: 'a@x.com', perms: new Set(['attendance:view']), employee: { id: 'e1', department_id: null } };
const app = () => {
  const a = express();
  a.use(express.json());
  a.use((req, _res, next) => { req.auth = auth; next(); });
  a.use('/attendance', router);
  a.use(errorHandler);
  return a;
};
const here = { lat: 12.9716, lng: 77.5946, accuracy_m: 18.5 };

beforeEach(() => {
  mockWrites.length = 0;
  for (const k of Object.keys(mockResults)) delete mockResults[k];
  jest.spyOn(console, 'error').mockImplementation(() => {});
  mockResults['app_settings:select'] = { data: null, error: null }; // defaults
});

describe('check-in with location', () => {
  beforeEach(() => {
    mockResults['attendance:select'] = { data: null, error: null }; // nothing today yet
    mockResults['attendance:insert'] = { data: { id: 'a1', employee_id: 'e1', work_date: '2026-12-14', check_in: new Date().toISOString(), check_out: null }, error: null };
    mockResults['attendance:update'] = { data: { id: 'a1' }, error: null };
  });

  test('stores the position with the punch', async () => {
    const res = await request(app()).post('/attendance/check-in').send(here);
    expect(res.status).toBe(201);
    const insert = mockWrites.find((w) => w.op === 'insert').values;
    expect(insert).toMatchObject({ check_in_lat: 12.9716, check_in_lng: 77.5946, check_in_accuracy_m: 18.5, status: 'present' });
  });

  test('rejects a punch with no location', async () => {
    const res = await request(app()).post('/attendance/check-in').send({});
    expect(res.status).toBe(400);
    expect(mockWrites.length).toBe(0);
  });

  test.each([
    ['latitude above 90', { lat: 91, lng: 10 }],
    ['latitude below -90', { lat: -90.5, lng: 10 }],
    ['longitude above 180', { lat: 10, lng: 181 }],
    ['text instead of numbers', { lat: '12.9', lng: '77.5' }],
    ['unknown fields', { ...here, address: 'x' }],
  ])('rejects %s', async (_name, body) => {
    const res = await request(app()).post('/attendance/check-in').send(body);
    expect(res.status).toBe(400);
    expect(mockWrites.length).toBe(0);
  });

  test('accuracy is optional', async () => {
    const res = await request(app()).post('/attendance/check-in').send({ lat: 12.9, lng: 77.5 });
    expect(res.status).toBe(201);
    expect(mockWrites.find((w) => w.op === 'insert').values.check_in_accuracy_m).toBeNull();
  });
});

describe('check-out with location', () => {
  beforeEach(() => {
    const checkedIn = new Date(Date.now() - 3600 * 1000).toISOString();
    mockResults['attendance:select'] = { data: { id: 'a1', employee_id: 'e1', work_date: '2026-12-14', check_in: checkedIn, check_out: null }, error: null };
    mockResults['attendance:update'] = { data: { id: 'a1', employee_id: 'e1', work_date: '2026-12-14', check_in: checkedIn }, error: null };
  });

  test('stores the position with the punch', async () => {
    const res = await request(app()).post('/attendance/check-out').send(here);
    expect(res.status).toBe(200);
    const update = mockWrites.find((w) => w.op === 'update' && w.values.check_out).values;
    expect(update).toMatchObject({ check_out_lat: 12.9716, check_out_lng: 77.5946, check_out_accuracy_m: 18.5 });
  });

  test('rejects a punch with no location', async () => {
    const res = await request(app()).post('/attendance/check-out').send({});
    expect(res.status).toBe(400);
    expect(mockWrites.length).toBe(0);
  });
});
