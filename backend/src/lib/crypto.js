const crypto = require('crypto');
const { env } = require('../config/env');

const key = () => crypto.createHash('sha256').update(env.encryptionKey).digest();

/** AES-256-GCM. Returns a "\\x…" hex string that Postgres accepts for a bytea column. */
function encrypt(plain) {
  const iv = crypto.randomBytes(12);
  const c = crypto.createCipheriv('aes-256-gcm', key(), iv);
  const enc = Buffer.concat([c.update(String(plain), 'utf8'), c.final()]);
  return '\\x' + Buffer.concat([iv, c.getAuthTag(), enc]).toString('hex');
}

function decrypt(hexBytea) {
  if (!hexBytea) return null;
  const buf = Buffer.from(String(hexBytea).replace(/^\\x/, ''), 'hex');
  const d = crypto.createDecipheriv('aes-256-gcm', key(), buf.subarray(0, 12));
  d.setAuthTag(buf.subarray(12, 28));
  return Buffer.concat([d.update(buf.subarray(28)), d.final()]).toString('utf8');
}

const last4 = (v) => String(v).slice(-4);

module.exports = { encrypt, decrypt, last4 };
