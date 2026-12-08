/**
 * Pure attendance / overtime / permission rules. Everything here is deterministic and unit-tested;
 * every number comes from settings so Super Admin can change the rules.
 */

const DEFAULT_ATTENDANCE = {
  standard_minutes: 490, // 8h 10m
  overtime_enabled: true,
  overtime_rate_per_hour: 30,
  overtime_rounding_minutes: 1,
  overtime_rounding_mode: 'floor', // floor | nearest | ceil
  overtime_min_minutes: 0,
  overtime_excluded_department_ids: [],
  work_start_time: '09:00',
  late_grace_minutes: 0,
  utc_offset_minutes: 330, // IST
};

const DEFAULT_LEAVE = {
  casual_leave_days_per_request: 1,
  monthly_permission_hours: 3,
  permission_hours_per_request: 1,
  permission_excess_deduction: { mode: 'half_day', fixed_amount: 0 }, // half_day | half_month | fixed
  working_days_per_month: 30,
};

/** Merge stored settings over defaults; tolerate legacy/invalid shapes. */
function normaliseSettings(key, stored) {
  const defaults = key === 'attendance' ? DEFAULT_ATTENDANCE : DEFAULT_LEAVE;
  const merged = { ...defaults, ...(stored && typeof stored === 'object' ? stored : {}) };
  if (key === 'leave') {
    const d = merged.permission_excess_deduction;
    merged.permission_excess_deduction = d && typeof d === 'object' ? { ...DEFAULT_LEAVE.permission_excess_deduction, ...d } : { ...DEFAULT_LEAVE.permission_excess_deduction };
  }
  return merged;
}

const hhmmToMinutes = (s) => {
  const [h, m] = String(s).split(':').map(Number);
  return h * 60 + m;
};

/** Minutes since local midnight for an instant, given a fixed UTC offset. */
function localMinutes(date, offset) {
  const t = Math.floor(new Date(date).getTime() / 60000) + offset;
  return ((t % 1440) + 1440) % 1440;
}

/** Local calendar date (YYYY-MM-DD) for an instant. */
function localDate(date, offset) {
  return new Date(new Date(date).getTime() + offset * 60000).toISOString().slice(0, 10);
}

function roundOvertime(rawMinutes, step, mode) {
  const s = Math.max(1, step || 1);
  if (mode === 'ceil') return Math.ceil(rawMinutes / s) * s;
  if (mode === 'nearest') return Math.round(rawMinutes / s) * s;
  return Math.floor(rawMinutes / s) * s;
}

/**
 * Work out a day's figures.
 * @param {{checkIn: string|Date, checkOut?: string|Date|null}} rec
 * @param {object} cfg attendance settings
 * @param {{departmentId?: string}} [emp]
 */
function computeDay(rec, cfg, emp = {}) {
  const out = { worked_minutes: 0, late_minutes: 0, early_leave_minutes: 0, overtime_minutes: 0 };
  if (!rec.checkIn) return out;
  const offset = cfg.utc_offset_minutes;
  const start = hhmmToMinutes(cfg.work_start_time);
  const inLocal = localMinutes(rec.checkIn, offset);
  out.late_minutes = Math.max(0, inLocal - (start + (cfg.late_grace_minutes || 0)));
  if (!rec.checkOut) return out;

  out.worked_minutes = Math.max(0, Math.floor((new Date(rec.checkOut) - new Date(rec.checkIn)) / 60000));
  const outLocal = localMinutes(rec.checkOut, offset);
  const end = start + cfg.standard_minutes;
  const sameDay = localDate(rec.checkIn, offset) === localDate(rec.checkOut, offset);
  if (sameDay && out.worked_minutes < cfg.standard_minutes && outLocal < end) out.early_leave_minutes = end - outLocal;

  const excluded = (cfg.overtime_excluded_department_ids || []).includes(emp.departmentId);
  if (cfg.overtime_enabled && !excluded && out.worked_minutes > cfg.standard_minutes) {
    const raw = out.worked_minutes - cfg.standard_minutes;
    out.overtime_minutes = raw < (cfg.overtime_min_minutes || 0) ? 0 : roundOvertime(raw, cfg.overtime_rounding_minutes, cfg.overtime_rounding_mode);
  }
  return out;
}

const overtimeAmount = (minutes, ratePerHour) => Math.round((minutes / 60) * ratePerHour * 100) / 100;

/** Would approving `hours` exceed the monthly permission allowance? */
function evaluatePermission(usedHours, hours, allowanceHours) {
  const after = usedHours + hours;
  return { usedAfter: after, exceeds: after > allowanceHours, excessHours: Math.max(0, after - Math.max(allowanceHours, usedHours)) };
}

/** Salary deduction for an over-allowance permission, per configured rule. */
function deductionAmount(basicSalary, rule, workingDays) {
  const basic = Number(basicSalary || 0);
  const days = Math.max(1, Number(workingDays) || 30);
  let amt = 0;
  if (rule.mode === 'half_month') amt = basic / 2;
  else if (rule.mode === 'fixed') amt = Number(rule.fixed_amount || 0);
  else amt = basic / days / 2; // half_day
  return Math.round(amt * 100) / 100;
}

/** Who may decide a leave/permission request. */
function canDecide({ approverPerms, approverEmployeeId, approverIsSuper, requesterEmployeeId, requesterManagerId, canSeeTeam }) {
  if (approverEmployeeId === requesterEmployeeId) return false; // never self-approve
  if (approverIsSuper) return true;
  if (!approverPerms) return false;
  return requesterManagerId === approverEmployeeId || canSeeTeam;
}

/** Roll attendance rows (+ leave/permission) into one employee's month. */
function summariseMonth({ rows, rate, leaveDays = 0, permissionHours = 0 }) {
  const present = rows.filter((r) => r.check_in);
  const sum = (k) => rows.reduce((a, r) => a + (r[k] || 0), 0);
  const ot = sum('overtime_minutes');
  return {
    days_present: present.length,
    leave_days: leaveDays,
    late_days: rows.filter((r) => r.late_minutes > 0).length,
    early_leave_days: rows.filter((r) => r.early_leave_minutes > 0).length,
    worked_minutes: sum('worked_minutes'),
    late_minutes: sum('late_minutes'),
    overtime_minutes: ot,
    overtime_amount: overtimeAmount(ot, rate),
    permission_hours: permissionHours,
  };
}

module.exports = { DEFAULT_ATTENDANCE, DEFAULT_LEAVE, normaliseSettings, hhmmToMinutes, localMinutes, localDate, roundOvertime, computeDay, overtimeAmount, evaluatePermission, deductionAmount, canDecide, summariseMonth };
