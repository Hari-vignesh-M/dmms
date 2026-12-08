const {
  DEFAULT_ATTENDANCE, DEFAULT_LEAVE, normaliseSettings, computeDay, overtimeAmount, roundOvertime,
  evaluatePermission, deductionAmount, canDecide, summariseMonth, localDate,
} = require('../src/lib/attendance');

// IST = UTC+5:30. 09:00 IST = 03:30Z.
const ist = (h, m = 0) => new Date(Date.UTC(2026, 5, 10, h - 5, m - 30)).toISOString();
const cfg = { ...DEFAULT_ATTENDANCE };

describe('overtime rule: standard 8h10m, ₹30/hour', () => {
  test('exactly 8h10m has no overtime', () => {
    const d = computeDay({ checkIn: ist(9), checkOut: ist(17, 10) }, cfg);
    expect(d.worked_minutes).toBe(490);
    expect(d.overtime_minutes).toBe(0);
  });

  test('spec example: 9h10m → 1 hour overtime → ₹30', () => {
    const d = computeDay({ checkIn: ist(9), checkOut: ist(18, 10) }, cfg);
    expect(d.worked_minutes).toBe(550);
    expect(d.overtime_minutes).toBe(60);
    expect(overtimeAmount(d.overtime_minutes, cfg.overtime_rate_per_hour)).toBe(30);
  });

  test('partial hours are paid pro-rata', () => {
    expect(overtimeAmount(90, 30)).toBe(45);
    expect(overtimeAmount(10, 30)).toBe(5);
  });

  test('overtime can be disabled or excluded by department', () => {
    const rec = { checkIn: ist(9), checkOut: ist(19) };
    expect(computeDay(rec, { ...cfg, overtime_enabled: false }).overtime_minutes).toBe(0);
    expect(computeDay(rec, { ...cfg, overtime_excluded_department_ids: ['d1'] }, { departmentId: 'd1' }).overtime_minutes).toBe(0);
    expect(computeDay(rec, { ...cfg, overtime_excluded_department_ids: ['d1'] }, { departmentId: 'd2' }).overtime_minutes).toBe(110);
  });

  test('minimum threshold and rounding are configurable', () => {
    const rec = { checkIn: ist(9), checkOut: ist(17, 35) }; // 8h35m worked = 25 min over
    expect(computeDay(rec, { ...cfg, overtime_min_minutes: 30 }).overtime_minutes).toBe(0);
    expect(computeDay(rec, { ...cfg, overtime_rounding_minutes: 30, overtime_rounding_mode: 'floor' }).overtime_minutes).toBe(0);
    expect(computeDay(rec, { ...cfg, overtime_rounding_minutes: 30, overtime_rounding_mode: 'ceil' }).overtime_minutes).toBe(30);
    expect(roundOvertime(40, 30, 'nearest')).toBe(30);
    expect(roundOvertime(50, 30, 'nearest')).toBe(60);
  });
});

describe('late arrival and early departure', () => {
  test('late after start time + grace', () => {
    expect(computeDay({ checkIn: ist(9, 20) }, cfg).late_minutes).toBe(20);
    expect(computeDay({ checkIn: ist(9, 20) }, { ...cfg, late_grace_minutes: 15 }).late_minutes).toBe(5);
    expect(computeDay({ checkIn: ist(8, 45) }, cfg).late_minutes).toBe(0);
  });

  test('early departure before the end of the standard day', () => {
    const d = computeDay({ checkIn: ist(9), checkOut: ist(16) }, cfg);
    expect(d.early_leave_minutes).toBe(70); // day ends 17:10
    expect(d.overtime_minutes).toBe(0);
  });

  test('no checkout yet → nothing worked', () => {
    expect(computeDay({ checkIn: ist(9) }, cfg).worked_minutes).toBe(0);
  });

  test('local date uses the configured offset', () => {
    expect(localDate('2026-06-10T20:00:00Z', 330)).toBe('2026-06-11'); // 01:30 IST next day
    expect(localDate('2026-06-10T20:00:00Z', 0)).toBe('2026-06-10');
  });
});

describe('hourly permission allowance', () => {
  test('within the 3 hour monthly allowance', () => {
    expect(evaluatePermission(2, 1, 3)).toMatchObject({ exceeds: false, excessHours: 0 });
  });
  test('the request that crosses the allowance exceeds it', () => {
    expect(evaluatePermission(3, 1, 3)).toMatchObject({ exceeds: true, excessHours: 1 });
    expect(evaluatePermission(2.5, 1, 3)).toMatchObject({ exceeds: true, excessHours: 0.5 });
  });
});

describe('salary deduction rule (configurable)', () => {
  test('half_day = half of one day of pay', () => {
    expect(deductionAmount(30000, { mode: 'half_day' }, 30)).toBe(500);
  });
  test('half_month and fixed', () => {
    expect(deductionAmount(30000, { mode: 'half_month' }, 30)).toBe(15000);
    expect(deductionAmount(30000, { mode: 'fixed', fixed_amount: 250 }, 30)).toBe(250);
  });
  test('unknown salary deducts nothing', () => {
    expect(deductionAmount(null, { mode: 'half_day' }, 30)).toBe(0);
  });
});

describe('who can decide a request', () => {
  const base = { approverPerms: true, approverEmployeeId: 'a', approverIsSuper: false, requesterEmployeeId: 'b', requesterManagerId: null, canSeeTeam: false };
  test('never your own request, even Super Admin', () => {
    expect(canDecide({ ...base, requesterEmployeeId: 'a', approverIsSuper: true })).toBe(false);
  });
  test('super admin can approve others', () => {
    expect(canDecide({ ...base, approverIsSuper: true })).toBe(true);
  });
  test('reporting manager with approve permission', () => {
    expect(canDecide({ ...base, requesterManagerId: 'a' })).toBe(true);
  });
  test('approver with team access', () => {
    expect(canDecide({ ...base, canSeeTeam: true })).toBe(true);
  });
  test('approve permission alone is not enough for an unrelated employee', () => {
    expect(canDecide(base)).toBe(false);
  });
  test('no approve permission', () => {
    expect(canDecide({ ...base, approverPerms: false, requesterManagerId: 'a' })).toBe(false);
  });
});

describe('settings & monthly summary', () => {
  test('legacy string deduction rule falls back to default shape', () => {
    const s = normaliseSettings('leave', { monthly_permission_hours: 4, permission_excess_deduction: 'half_salary' });
    expect(s.monthly_permission_hours).toBe(4);
    expect(s.permission_excess_deduction).toEqual(DEFAULT_LEAVE.permission_excess_deduction);
  });
  test('defaults fill missing keys', () => {
    expect(normaliseSettings('attendance', {}).standard_minutes).toBe(490);
  });
  test('month summary keeps overtime hours and amount separate', () => {
    const s = summariseMonth({
      rows: [
        { check_in: 'x', worked_minutes: 550, late_minutes: 0, early_leave_minutes: 0, overtime_minutes: 60 },
        { check_in: 'x', worked_minutes: 480, late_minutes: 15, early_leave_minutes: 0, overtime_minutes: 0 },
        { check_in: 'x', worked_minutes: 600, late_minutes: 0, early_leave_minutes: 0, overtime_minutes: 110 },
      ],
      rate: 30, leaveDays: 1, permissionHours: 2,
    });
    expect(s).toMatchObject({ days_present: 3, late_days: 1, overtime_minutes: 170, overtime_amount: 85, leave_days: 1, permission_hours: 2 });
  });
});
