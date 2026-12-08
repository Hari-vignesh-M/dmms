const { createClient } = require('@supabase/supabase-js');
const { env } = require('../config/env');

let client;
/** Service-role client. Server only; bypasses RLS, so every route must call requirePerm(). */
function db() {
  if (!client) {
    client = createClient(env.supabaseUrl, env.serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
  }
  return client;
}

module.exports = { db };
