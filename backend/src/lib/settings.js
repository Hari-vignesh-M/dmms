const { db } = require('./supabase');
const { unwrap } = require('./http');
const { normaliseSettings } = require('./attendance');

/** Load a settings group ('attendance' | 'leave') merged over defaults. */
async function getSettings(key) {
  const { data, error } = await db().from('app_settings').select('value').eq('key', key).maybeSingle();
  if (error) unwrap({ error });
  return normaliseSettings(key, data?.value);
}

module.exports = { getSettings };
