const { stageSideEffects, STAGES } = require('../src/modules/videos/stage');
const { summariseWorkload } = require('../src/modules/editing/routes');

describe('video stage side effects', () => {
  const today = new Date().toISOString().slice(0, 10);

  test('has the 11 production stages in order', () => {
    expect(STAGES).toHaveLength(11);
    expect(STAGES[0]).toBe('planning');
    expect(STAGES[10]).toBe('delivered');
  });

  test('changes_requested increments revisions and reopens editing', () => {
    const u = stageSideEffects({ revision_count: 2, editing_completed_date: '2026-01-01' }, 'changes_requested');
    expect(u).toMatchObject({ stage: 'changes_requested', revision_count: 3, editing_completed_date: null });
  });

  test('editing start date is set once', () => {
    expect(stageSideEffects({}, 'editing_in_progress').editing_start_date).toBe(today);
    expect(stageSideEffects({ editing_start_date: '2026-01-01' }, 'editing_in_progress').editing_start_date).toBeUndefined();
  });

  test('delivery and review dates', () => {
    expect(stageSideEffects({}, 'delivered').delivery_date).toBe(today);
    expect(stageSideEffects({}, 'client_review').client_review_date).toBe(today);
    expect(stageSideEffects({}, 'raw_footage_uploaded').upload_date).toBe(today);
  });
});

describe('editor workload', () => {
  const emp = (id, name) => ({ id, full_name: name });
  test('aggregates active, overdue, completed, revisions per editor', () => {
    const rows = [
      { employee: emp('a', 'Asha'), video: { stage: 'editing_in_progress', editing_deadline: '2026-01-01', revision_count: 1 } },
      { employee: emp('a', 'Asha'), video: { stage: 'delivered', editing_deadline: '2026-01-01', revision_count: 0 } },
      { employee: emp('a', 'Asha'), video: { stage: 'client_review', editing_deadline: '2026-01-01', revision_count: 0 } },
      { employee: emp('b', 'Bala'), video: { stage: 'editing_assigned', editing_deadline: '2999-01-01', revision_count: 0 } },
    ];
    const out = summariseWorkload(rows, '2026-06-01');
    const asha = out.find((e) => e.employee_id === 'a');
    expect(asha).toMatchObject({ total: 3, active: 1, overdue: 1, completed: 1, revisions: 1 });
    expect(out.find((e) => e.employee_id === 'b')).toMatchObject({ active: 1, overdue: 0 });
  });
});
