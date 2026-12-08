const { HttpError } = require('../lib/http');

/** validate(zodSchema) parses req.body and replaces it with the clean result. */
const validate = (schema) => (req, _res, next) => {
  const r = schema.safeParse(req.body);
  if (!r.success) {
    const details = r.error.issues.map((i) => ({ field: i.path.join('.'), message: i.message }));
    return next(new HttpError(400, details[0] ? `${details[0].field || 'body'}: ${details[0].message}` : 'Invalid request', details));
  }
  req.body = r.data;
  next();
};

module.exports = { validate };
