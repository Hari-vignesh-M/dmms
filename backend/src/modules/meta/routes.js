const express = require('express');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { validate } = require('../../middleware/validate');
const { audit } = require('../../lib/audit');
const { crudRouter } = require('../../lib/crud');

const r = express.Router();
const date = z.string().date().optional().nullable();
const txt = (n) => z.string().trim().max(n).optional().nullable();
const count = z.number().int().min(0).max(1e10).optional();

const campaignSchema = z.object({
  client_id: z.string().uuid(),
  assigned_employee_id: z.string().uuid().optional().nullable(),
  meta_business_ref: txt(120), // an account reference only — never store credentials
  name: z.string().trim().min(2).max(160),
  start_date: date,
  end_date: date,
  ad_budget: z.number().min(0).max(1e9).optional(), // client-funded ad spend, separate from agency fees
  status: z.enum(['planned', 'active', 'paused', 'completed', 'cancelled']).optional(),
  reach: count,
  impressions: count,
  engagement: count,
  leads: count,
  notes: txt(1000),
}).refine((v) => !v.start_date || !v.end_date || v.end_date >= v.start_date, { message: 'End date must be on or after start date', path: ['end_date'] });

const postSchema = z.object({
  client_id: z.string().uuid(),
  campaign_id: z.string().uuid().optional().nullable(),
  assigned_employee_id: z.string().uuid().optional().nullable(),
  platform: z.enum(['instagram', 'facebook', 'both']).optional(),
  title: z.string().trim().min(2).max(160),
  caption: txt(2200),
  planned_date: z.string().date(),
  status: z.enum(['planned', 'scheduled', 'published', 'cancelled']).optional(),
  post_url: z.string().trim().url().optional().nullable(),
});

/** Totals for the performance report. Pure, unit-tested. */
function summariseMeta(campaigns, posts, monthPrefix) {
  const sum = (k) => campaigns.reduce((a, c) => a + Number(c[k] || 0), 0);
  const engagementRate = sum('impressions') > 0 ? Math.round((sum('engagement') / sum('impressions')) * 1000) / 10 : 0;
  const inMonth = posts.filter((p) => (p.planned_date || '').startsWith(monthPrefix));
  return {
    campaigns: campaigns.length,
    activeCampaigns: campaigns.filter((c) => c.status === 'active').length,
    adBudget: sum('ad_budget'),
    reach: sum('reach'),
    impressions: sum('impressions'),
    engagement: sum('engagement'),
    leads: sum('leads'),
    engagementRate,
    postsPlanned: inMonth.length,
    postsPublished: inMonth.filter((p) => p.status === 'published').length,
    byCampaign: campaigns.map((c) => ({ name: c.name, value: Number(c.reach || 0) })).filter((c) => c.value > 0).slice(0, 8),
  };
}

r.get('/summary', requirePerm('meta', 'view'), asyncHandler(async (req, res) => {
  const month = /^\d{4}-\d{2}$/.test(req.query.month || '') ? req.query.month : new Date().toISOString().slice(0, 7);
  let cq = db().from('meta_campaigns').select('name, status, ad_budget, reach, impressions, engagement, leads');
  let pq = db().from('meta_posts').select('planned_date, status');
  if (req.query.client_id) { cq = cq.eq('client_id', req.query.client_id); pq = pq.eq('client_id', req.query.client_id); }
  const [c, p] = await Promise.all([cq, pq]);
  res.json(summariseMeta(unwrap(c), unwrap(p), month));
}));

r.use('/campaigns', crudRouter({
  table: 'meta_campaigns', module: 'meta', entity: 'meta_campaign',
  select: '*, client:clients(id,business_name), assignee:employees(id,full_name)',
  createSchema: campaignSchema, searchCols: ['name', 'meta_business_ref'], filters: ['client_id', 'status', 'assigned_employee_id'],
}));

const postsRouter = crudRouter({
  table: 'meta_posts', module: 'meta', entity: 'meta_post',
  select: '*, client:clients(id,business_name), assignee:employees(id,full_name), campaign:meta_campaigns(id,name)',
  createSchema: postSchema, searchCols: ['title', 'caption'], filters: ['client_id', 'status', 'platform', 'campaign_id'],
  orderBy: 'planned_date', ascending: true,
});
r.use('/posts', postsRouter);

// One-click publish: stamps the time and optional link.
r.patch('/posts/:id/publish', requirePerm('meta', 'edit'), validate(z.object({ post_url: z.string().trim().url().optional().nullable() })), asyncHandler(async (req, res) => {
  const row = unwrap(await db().from('meta_posts').update({ status: 'published', published_at: new Date().toISOString(), ...(req.body.post_url ? { post_url: req.body.post_url } : {}) }).eq('id', req.params.id).select().maybeSingle(), 'Post not found');
  await audit(req, { action: 'publish', entity: 'meta_post', entityId: row.id });
  res.json(row);
}));

module.exports = r;
module.exports.summariseMeta = summariseMeta;
