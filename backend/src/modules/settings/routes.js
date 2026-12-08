const express = require('express');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, HttpError } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { audit } = require('../../lib/audit');
const { getSettings } = require('../../lib/settings');

const r = express.Router();
const hhmm = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/, 'Use HH:MM (24-hour)');

const schemas = {
  attendance: z.object({
    standard_minutes: z.number().int().min(60).max(960),
    overtime_enabled: z.boolean(),
    overtime_rate_per_hour: z.number().min(0).max(100000),
    overtime_rounding_minutes: z.number().int().min(1).max(60),
    overtime_rounding_mode: z.enum(['floor', 'nearest', 'ceil']),
    overtime_min_minutes: z.number().int().min(0).max(480),
    overtime_excluded_department_ids: z.array(z.string().uuid()).max(100),
    work_start_time: hhmm,
    late_grace_minutes: z.number().int().min(0).max(240),
    utc_offset_minutes: z.number().int().min(-720).max(840),
  }).strict(),
  leave: z.object({
    casual_leave_days_per_request: z.number().int().min(1).max(5),
    monthly_permission_hours: z.number().min(0).max(40),
    permission_hours_per_request: z.number().min(0.5).max(8),
    permission_excess_deduction: z.object({ mode: z.enum(['half_day', 'half_month', 'fixed']), fixed_amount: z.number().min(0).max(1e7) }).strict(),
    working_days_per_month: z.number().int().min(20).max(31),
  }).strict(),
};

r.get('/', requirePerm('settings', 'view'), asyncHandler(async (_req, res) => {
  res.json({ attendance: await getSettings('attendance'), leave: await getSettings('leave') });
}));

r.put('/:key', requirePerm('settings', 'edit'), asyncHandler(async (req, res) => {
  const schema = schemas[req.params.key];
  if (!schema) throw new HttpError(404, 'Unknown settings group');
  const parsed = schema.safeParse(req.body);
  if (!parsed.success) {
    const i = parsed.error.issues[0];
    throw new HttpError(400, `${i.path.join('.') || 'body'}: ${i.message}`);
  }
  const before = await getSettings(req.params.key);
  unwrap(await db().from('app_settings').upsert({ key: req.params.key, value: parsed.data, updated_at: new Date().toISOString() }, { onConflict: 'key' }));
  await audit(req, { action: 'update', entity: 'settings', entityId: req.params.key, before, after: parsed.data });
  res.json(parsed.data);
}));

module.exports = r;
