const { HttpError } = require('../lib/http');
const { can } = require('../lib/permissions');

/** Route guard: requirePerm('clients', 'edit'). Always enforced server-side. */
const requirePerm = (module, action) => (req, _res, next) => {
  if (!req.auth || !can(req.auth.perms, module, action)) {
    return next(new HttpError(403, `You do not have permission to ${action} ${module}`));
  }
  next();
};

/** Passes if the user holds ANY of the listed [module, action] pairs. */
const requireAny = (...pairs) => (req, _res, next) => {
  if (req.auth && pairs.some(([m, a]) => can(req.auth.perms, m, a))) return next();
  next(new HttpError(403, 'You do not have permission for this action'));
};

module.exports = { requirePerm, requireAny };
