require('dotenv').config();

const env = {
  port: Number(process.env.PORT || 4000),
  nodeEnv: process.env.NODE_ENV || 'development',
  supabaseUrl: process.env.SUPABASE_URL,
  serviceKey: process.env.SUPABASE_SERVICE_ROLE_KEY,
  corsOrigins: (process.env.CORS_ORIGINS || '').split(',').map((s) => s.trim()).filter(Boolean),
  encryptionKey: process.env.DATA_ENCRYPTION_KEY || '',
};

function assertEnv() {
  const missing = ['SUPABASE_URL', 'SUPABASE_SERVICE_ROLE_KEY', 'DATA_ENCRYPTION_KEY'].filter((k) => !process.env[k]);
  if (missing.length) throw new Error(`Missing environment variables: ${missing.join(', ')}`);
  if (env.encryptionKey.length < 32) throw new Error('DATA_ENCRYPTION_KEY must be at least 32 characters (use a long random string)');
  if (env.nodeEnv === 'production' && env.corsOrigins.length === 0) throw new Error('CORS_ORIGINS must list your frontend origin(s) in production');
}

module.exports = { env, assertEnv };
