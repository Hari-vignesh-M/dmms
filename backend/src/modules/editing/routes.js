const express = require('express');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');

const r = express.Router();
const ACTIVE = ['editing_assigned', 'editing_in_progress', 'internal_review', 'changes_requested'];
const today = () => new Date().toISOString().slice(0, 10);

/** Aggregate editor assignment rows → per-editor workload. Pure, unit-tested. */
function summariseWorkload(rows, todayStr = today()) {
  const by = new Map();
  for (const a of rows) {
    if (!a.video || !a.employee) continue;
    const e = by.get(a.employee.id) || { employee_id: a.employee.id, name: a.employee.full_name, total: 0, active: 0, overdue: 0, completed: 0, revisions: 0 };
    e.total += 1;
    if (ACTIVE.includes(a.video.stage)) e.active += 1;
    if (['approved', 'delivered'].includes(a.video.stage)) e.completed += 1;
    if (a.video.editing_deadline && a.video.editing_deadline < todayStr && !['client_review', 'approved', 'delivered'].includes(a.video.stage)) e.overdue += 1;
    e.revisions += a.video.revision_count || 0;
    by.set(a.employee.id, e);
  }
  return [...by.values()].sort((x, y) => y.active - x.active || x.name.localeCompare(y.name));
}

// Workload per editor (multiple editors may share a client).
r.get('/workload', requirePerm('editing', 'view'), asyncHandler(async (_req, res) => {
  const rows = unwrap(await db().from('video_assignments')
    .select('employee:employees(id, full_name), video:videos(stage, editing_deadline, revision_count)')
    .eq('role', 'editor'));
  res.json(summariseWorkload(rows));
}));

module.exports = r;
module.exports.summariseWorkload = summariseWorkload;
