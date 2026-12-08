/** Pure equipment rules (unit-tested; routes only do I/O). */

const STATUSES = ['available', 'assigned', 'in_use', 'under_maintenance', 'damaged', 'lost'];
const CATEGORIES = ['camera', 'lens', 'tripod', 'microphone', 'light', 'battery', 'memory_card', 'gimbal', 'accessory'];
// Statuses an admin may set directly; "assigned"/"in_use" only come from issuing the item.
const MANUAL_STATUSES = ['available', 'under_maintenance', 'damaged', 'lost'];
const RETURN_OUTCOMES = ['available', 'under_maintenance', 'damaged', 'lost'];

const openAssignment = (assignments = []) => assignments.find((a) => !a.actual_return_date) || null;

/** Only an item on the shelf can be issued. */
const canIssue = (status) => status === 'available';

const isOverdue = (assignment, today) => !!assignment && !assignment.actual_return_date && !!assignment.expected_return_date && assignment.expected_return_date < today;

function summariseEquipment(items, today) {
  const byStatus = {};
  const byCategory = {};
  let overdueReturns = 0;
  let totalValue = 0;
  for (const e of items) {
    byStatus[e.status] = (byStatus[e.status] || 0) + 1;
    byCategory[e.category] = (byCategory[e.category] || 0) + 1;
    totalValue += Number(e.purchase_price || 0);
    if (isOverdue(openAssignment(e.assignments), today)) overdueReturns += 1;
  }
  return {
    total: items.length,
    available: byStatus.available || 0,
    assigned: (byStatus.assigned || 0) + (byStatus.in_use || 0),
    under_maintenance: byStatus.under_maintenance || 0,
    damaged: byStatus.damaged || 0,
    lost: byStatus.lost || 0,
    overdue_returns: overdueReturns,
    total_value: Math.round(totalValue * 100) / 100,
    by_status: Object.entries(byStatus).map(([name, value]) => ({ name, value })),
    by_category: Object.entries(byCategory).map(([name, value]) => ({ name, value })),
  };
}

module.exports = { STATUSES, CATEGORIES, MANUAL_STATUSES, RETURN_OUTCOMES, openAssignment, canIssue, isOverdue, summariseEquipment };
