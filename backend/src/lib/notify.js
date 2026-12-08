const { db } = require('./supabase');

/** Create in-app notifications for employees (by employee id). Never throws. */
async function notifyEmployees(employeeIds, { kind, title, body, link }) {
  try {
    const ids = [...new Set(employeeIds.filter(Boolean))];
    if (!ids.length) return;
    const { data } = await db().from('employees').select('user_id').in('id', ids).not('user_id', 'is', null);
    const rows = (data || []).map((e) => ({ user_id: e.user_id, kind, title, body, link }));
    if (rows.length) await db().from('notifications').insert(rows);
  } catch (e) {
    console.error('notify failed', e.message);
  }
}

module.exports = { notifyEmployees };
