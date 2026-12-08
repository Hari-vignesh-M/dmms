const express = require('express');
const cors = require('cors');
const helmet = require('helmet');
const rateLimit = require('express-rate-limit');
const { env } = require('./config/env');
const { authenticate } = require('./middleware/auth');
const { notFound, errorHandler } = require('./middleware/error');

function createApp() {
  const app = express();
  app.set('trust proxy', 1); // behind Render's proxy
  app.use(helmet());
  app.use(cors({
    origin: (origin, cb) => {
      if (!origin || env.corsOrigins.includes(origin)) return cb(null, true);
      cb(new Error('Origin not allowed by CORS'));
    },
  }));
  app.use(express.json({ limit: '1mb' }));
  app.use(rateLimit({ windowMs: 60_000, limit: 300, standardHeaders: true, legacyHeaders: false }));

  // Changes (POST/PUT/PATCH/DELETE) get a tighter budget than reads: slows scripted abuse and brute force.
  const writeLimiter = rateLimit({ windowMs: 60_000, limit: 90, standardHeaders: true, legacyHeaders: false, skip: (req) => req.method === 'GET' || req.method === 'HEAD' || req.method === 'OPTIONS', message: { error: 'Too many changes in a short time. Please slow down and try again shortly.' } });
  app.use('/api/v1', writeLimiter);

  app.get('/health', (_req, res) => res.json({ ok: true }));

  const api = express.Router();
  api.use(authenticate); // every API route requires a valid session; each route then enforces requirePerm()
  api.use('/auth', require('./modules/auth/routes'));
  api.use('/access', require('./modules/access/routes'));
  api.use('/org', require('./modules/org/routes'));
  api.use('/employees', require('./modules/employees/routes'));
  api.use('/clients', require('./modules/clients/routes'));
  api.use('/projects', require('./modules/projects/routes'));
  api.use('/videos', require('./modules/videos/routes'));
  api.use('/shoots', require('./modules/shoots/routes'));
  api.use('/editing', require('./modules/editing/routes'));
  api.use('/delivery', require('./modules/delivery/routes'));
  api.use('/coordinator', require('./modules/coordinator/routes'));
  api.use('/meta', require('./modules/meta/routes'));
  api.use('/attendance', require('./modules/attendance/routes'));
  api.use('/leave', require('./modules/leave/routes'));
  api.use('/settings', require('./modules/settings/routes'));
  api.use('/equipment', require('./modules/equipment/routes'));
  api.use('/accounts', require('./modules/accounts/routes'));
  api.use('/payroll', require('./modules/payroll/routes'));
  api.use('/notifications', require('./modules/notifications/routes'));
  api.use('/reports', require('./modules/reports/routes'));
  api.use('/audit-logs', require('./modules/audit/routes'));
  api.use('/dashboard', require('./modules/dashboard/routes'));
  app.use('/api/v1', api);

  app.use(notFound);
  app.use(errorHandler);
  return app;
}

module.exports = { createApp };
