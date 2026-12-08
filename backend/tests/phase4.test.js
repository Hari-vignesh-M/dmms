const { approvalStatus, summariseDelivery } = require('../src/modules/delivery/routes');
const { summariseClient } = require('../src/modules/coordinator/routes');
const { summariseMeta } = require('../src/modules/meta/routes');

describe('delivery', () => {
  test('approval status derives from stage', () => {
    expect(approvalStatus('delivered')).toBe('approved');
    expect(approvalStatus('approved')).toBe('approved');
    expect(approvalStatus('client_review')).toBe('under_review');
    expect(approvalStatus('changes_requested')).toBe('rejected');
    expect(approvalStatus('editing_in_progress')).toBe('pending');
  });

  test('summary counts overdue, due this week, awaiting client', () => {
    const v = [
      { stage: 'editing_in_progress', expected_delivery_date: '2026-06-01' },
      { stage: 'planning', expected_delivery_date: '2026-06-12' },
      { stage: 'planning', expected_delivery_date: '2026-07-30' },
      { stage: 'client_review', expected_delivery_date: '2026-06-30' },
      { stage: 'changes_requested', expected_delivery_date: null },
      { stage: 'delivered', delivery_date: '2026-06-05' },
      { stage: 'delivered', delivery_date: '2026-05-05' },
    ];
    expect(summariseDelivery(v, '2026-06-10')).toEqual({ pending: 5, overdue: 1, dueThisWeek: 1, awaitingClient: 1, changesRequested: 1, deliveredThisMonth: 1 });
  });
});

describe('coordinator client summary', () => {
  test('counts work, overdue, next shoot and follow-ups', () => {
    const s = summariseClient(
      { id: 'c1', business_name: 'Acme', status: 'active', videos_per_month: 8 },
      [
        { stage: 'delivered', delivery_date: '2026-06-02', expected_delivery_date: '2026-06-02' },
        { stage: 'editing_in_progress', expected_delivery_date: '2026-06-01' },
        { stage: 'client_review', expected_delivery_date: '2026-06-20' },
        { stage: 'changes_requested', expected_delivery_date: '2026-06-25' },
      ],
      [{ shoot_date: '2026-06-18', status: 'scheduled' }, { shoot_date: '2026-06-12', status: 'cancelled' }, { shoot_date: '2026-06-01', status: 'completed' }],
      [{ status: 'open', due_date: '2026-06-05' }, { status: 'open', due_date: '2026-06-15' }, { status: 'done', due_date: '2026-06-01' }],
      '2026-06-10',
    );
    expect(s).toMatchObject({ total: 4, pending: 3, overdue: 1, awaiting_client: 1, revisions_open: 1, delivered_this_month: 1, next_shoot: '2026-06-18', open_follow_ups: 2, overdue_follow_ups: 1 });
  });
});

describe('meta summary', () => {
  test('totals, engagement rate and monthly posts', () => {
    const s = summariseMeta(
      [
        { name: 'A', status: 'active', ad_budget: 1000, reach: 5000, impressions: 10000, engagement: 500, leads: 20 },
        { name: 'B', status: 'completed', ad_budget: 500, reach: 0, impressions: 0, engagement: 0, leads: 0 },
      ],
      [{ planned_date: '2026-06-03', status: 'published' }, { planned_date: '2026-06-20', status: 'planned' }, { planned_date: '2026-07-01', status: 'planned' }],
      '2026-06',
    );
    expect(s).toMatchObject({ campaigns: 2, activeCampaigns: 1, adBudget: 1500, reach: 5000, engagementRate: 5, leads: 20, postsPlanned: 2, postsPublished: 1 });
    expect(s.byCampaign).toEqual([{ name: 'A', value: 5000 }]);
  });
  test('engagement rate is 0 with no impressions', () => {
    expect(summariseMeta([], [], '2026-06').engagementRate).toBe(0);
  });
});
