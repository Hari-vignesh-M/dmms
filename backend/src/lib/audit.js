const { db } = require('./supabase');

/** Append an audit row. Never throws: auditing must not break the request. */
async function audit(req, { action, entity, entityId, before, after }) {
  try {
    await db().from('audit_logs').insert({
      actor_id: req.auth?.userId ?? null,
      actor_email: req.auth?.email ?? null,
      action,
      entity,
      entity_id: entityId ? String(entityId) : null,
      before: before ?? null,
      after: after ?? null,
      ip: req.ip,
    });
  } catch (e) {
    console.error('audit failed', e.message);
  }
}

/** Strip fields that must never be written to the log. */
function redact(obj, keys = ['password', 'account_number', 'account_number_enc']) {
  if (!obj) return obj;
  const copy = { ...obj };
  for (const k of keys) if (k in copy) copy[k] = '[redacted]';
  return copy;
}

module.exports = { audit, redact };
