const { HttpError } = require('../lib/http');

const notFound = (_req, _res, next) => next(new HttpError(404, 'Route not found'));

// eslint-disable-next-line no-unused-vars
const errorHandler = (err, req, res, _next) => {
  const status = err.status || 500;
  // One greppable line per failure: which request broke and why (the HTTP body stays generic in production).
  if (status >= 500) console.error(`[${status}] ${req.method} ${req.originalUrl} -> ${err.message}`);
  if (status >= 500) console.error(err);
  res.status(status).json({
    error: status >= 500 && process.env.NODE_ENV === 'production' ? 'Internal server error' : err.message,
    details: err.details,
  });
};

module.exports = { notFound, errorHandler };
