const { summariseEquipment, canIssue, openAssignment, isOverdue } = require('../src/lib/equipment');
const { netPaid, invoiceStatus, outstanding, validatePayment, computePayslip, monthBounds, salaryOn, invoiceNumber } = require('../src/lib/finance');
const { toCsv, cell } = require('../src/lib/csv');

describe('equipment', () => {
  const today = '2026-06-10';
  const items = [
    { category: 'camera', status: 'available', purchase_price: 100000, assignments: [{ actual_return_date: '2026-05-01', expected_return_date: '2026-05-01' }] },
    { category: 'camera', status: 'assigned', purchase_price: 50000, assignments: [{ actual_return_date: null, expected_return_date: '2026-06-01' }] },
    { category: 'lens', status: 'in_use', purchase_price: 20000, assignments: [{ actual_return_date: null, expected_return_date: '2026-06-30' }] },
    { category: 'light', status: 'damaged', purchase_price: null, assignments: [] },
    { category: 'light', status: 'under_maintenance', purchase_price: 1000, assignments: [] },
  ];

  test('only available items can be issued', () => {
    expect(canIssue('available')).toBe(true);
    for (const s of ['assigned', 'in_use', 'damaged', 'lost', 'under_maintenance']) expect(canIssue(s)).toBe(false);
  });

  test('open assignment ignores returned ones', () => {
    expect(openAssignment(items[0].assignments)).toBeNull();
    expect(openAssignment(items[1].assignments)).not.toBeNull();
  });

  test('overdue means open and past the expected return date', () => {
    expect(isOverdue(items[1].assignments[0], today)).toBe(true);
    expect(isOverdue(items[2].assignments[0], today)).toBe(false);
    expect(isOverdue(items[0].assignments[0], today)).toBe(false);
    expect(isOverdue(null, today)).toBe(false);
  });

  test('summary counts', () => {
    const s = summariseEquipment(items, today);
    expect(s).toMatchObject({ total: 5, available: 1, assigned: 2, damaged: 1, under_maintenance: 1, lost: 0, overdue_returns: 1, total_value: 171000 });
    expect(s.by_category.find((c) => c.name === 'camera').value).toBe(2);
  });
});

describe('invoices and payments', () => {
  const today = '2026-06-10';

  test('refunds subtract, advances add', () => {
    expect(netPaid([{ amount: 1000, kind: 'payment' }, { amount: 500, kind: 'advance' }, { amount: 200, kind: 'refund' }])).toBe(1300);
    expect(netPaid([])).toBe(0);
  });

  test('status moves pending → partial → paid', () => {
    expect(invoiceStatus({ total: 1000, paid: 0, dueDate: '2026-07-01', today })).toBe('pending');
    expect(invoiceStatus({ total: 1000, paid: 400, dueDate: '2026-07-01', today })).toBe('partial');
    expect(invoiceStatus({ total: 1000, paid: 1000, dueDate: '2026-07-01', today })).toBe('paid');
  });

  test('past due with a balance is overdue, even if partly paid; fully paid is never overdue', () => {
    expect(invoiceStatus({ total: 1000, paid: 0, dueDate: '2026-06-01', today })).toBe('overdue');
    expect(invoiceStatus({ total: 1000, paid: 400, dueDate: '2026-06-01', today })).toBe('overdue');
    expect(invoiceStatus({ total: 1000, paid: 1000, dueDate: '2026-06-01', today })).toBe('paid');
    expect(invoiceStatus({ total: 1000, paid: 0, dueDate: null, today })).toBe('pending');
    expect(invoiceStatus({ total: 1000, paid: 0, dueDate: '2026-06-01', today, cancelled: true })).toBe('cancelled');
  });

  test('a payment cannot exceed the balance and a refund cannot exceed what was paid', () => {
    expect(validatePayment({ total: 1000, paid: 400, amount: 600, kind: 'payment' })).toBeNull();
    expect(validatePayment({ total: 1000, paid: 400, amount: 601, kind: 'payment' })).toMatch(/more than the balance/);
    expect(validatePayment({ total: 1000, paid: 400, amount: 400, kind: 'refund' })).toBeNull();
    expect(validatePayment({ total: 1000, paid: 400, amount: 401, kind: 'refund' })).toMatch(/Refund/);
    expect(outstanding(1000, 1200)).toBe(0);
  });

  test('invoice numbers are zero padded per month', () => {
    expect(invoiceNumber('2026-06-10', 7)).toBe('INV-202606-0007');
  });
});

describe('payroll', () => {
  test('net = basic + overtime − deductions', () => {
    expect(computePayslip({ basic: 30000, overtime: 85, deductions: 500 })).toEqual({ basic_salary: 30000, overtime_amount: 85, deductions_total: 500, net_payable: 29585, shortfall: 0 });
  });

  test('net never goes below zero; shortfall is reported', () => {
    expect(computePayslip({ basic: 1000, overtime: 0, deductions: 1500 })).toMatchObject({ net_payable: 0, shortfall: 500 });
  });

  test('rounding to paise', () => {
    expect(computePayslip({ basic: 100.1, overtime: 0.2, deductions: 0.05 }).net_payable).toBe(100.25);
  });

  test('month bounds handle leap years and 30-day months', () => {
    expect(monthBounds('2028-02')).toEqual({ from: '2028-02-01', to: '2028-02-29' });
    expect(monthBounds('2026-06')).toEqual({ from: '2026-06-01', to: '2026-06-30' });
  });

  test('salary in force is the latest one effective on or before the date', () => {
    const rows = [{ basic_salary: 20000, effective_from: '2025-01-01' }, { basic_salary: 25000, effective_from: '2026-04-01' }, { basic_salary: 30000, effective_from: '2026-07-01' }];
    expect(salaryOn(rows, '2026-06-30').basic_salary).toBe(25000);
    expect(salaryOn(rows, '2024-12-31')).toBeNull();
  });
});

describe('csv export', () => {
  test('quotes commas, quotes and newlines', () => {
    expect(cell('a,b')).toBe('"a,b"');
    expect(cell('say "hi"')).toBe('"say ""hi"""');
    expect(cell('x\ny')).toBe('"x\ny"');
  });

  test('neutralises spreadsheet formulas but leaves numbers alone', () => {
    expect(cell('=SUM(A1:A9)')).toBe("'=SUM(A1:A9)");
    expect(cell('+91 98765')).toBe("'+91 98765");
    expect(cell(-5)).toBe('-5');
    expect(cell(null)).toBe('');
  });

  test('builds header and rows', () => {
    expect(toCsv([{ key: 'a', label: 'A' }, { key: 'b', label: 'B' }], [{ a: 1, b: 'x' }, { a: 2, b: null }])).toBe('A,B\r\n1,x\r\n2,');
  });
});
