class HttpError extends Error {
  constructor(status, message, details) {
    super(message);
    this.status = status;
    this.details = details;
  }
}

const asyncHandler = (fn) => (req, res, next) => Promise.resolve(fn(req, res, next)).catch(next);

/** Throw a clean HttpError from a Supabase result. */
function unwrap({ data, error }, notFoundMsg) {
  if (error) {
    if (error.code === '23505') throw new HttpError(409, 'A record with the same unique value already exists');
    if (error.code === '23503') throw new HttpError(409, 'Referenced or dependent record prevents this action');
    if (error.code === '22P02' || error.code === '23514') throw new HttpError(400, 'Invalid value supplied');
    throw new HttpError(500, error.message);
  }
  if (notFoundMsg && (data === null || data === undefined)) throw new HttpError(404, notFoundMsg);
  return data;
}

function pageParams(query) {
  const page = Math.max(1, parseInt(query.page, 10) || 1);
  const pageSize = Math.min(100, Math.max(1, parseInt(query.pageSize, 10) || 20));
  return { page, pageSize, from: (page - 1) * pageSize, to: page * pageSize - 1 };
}

module.exports = { HttpError, asyncHandler, unwrap, pageParams };
