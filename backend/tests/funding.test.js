const { METHODS, fundingProblem, bankBalanceOf, cashBalanceOf, shortfallProblem, signed, withRunningBalance } = require('../src/lib/finance');

describe('funding source rules', () => {
  test('cash needs no bank; every other method must name one', () => {
    expect(fundingProblem({ method: 'cash', bankAccountId: null })).toBeNull();
    for (const m of ['bank_transfer', 'upi', 'gpay', 'other']) {
      expect(fundingProblem({ method: m, bankAccountId: null })).toBe('Choose the bank account for this payment');
      expect(fundingProblem({ method: m, bankAccountId: 'b1' })).toBeNull();
    }
    expect(METHODS).toEqual(['cash', 'bank_transfer', 'upi', 'gpay', 'other']);
  });

  test('bank balance = opening + credits − debits', () => {
    const txns = [{ direction: 'credit', amount: 5000 }, { direction: 'debit', amount: 1250.5 }, { direction: 'debit', amount: 100 }];
    expect(bankBalanceOf(10000, txns)).toBe(13649.5);
    expect(bankBalanceOf(0, [])).toBe(0);
    expect(signed('credit', 10)).toBe(10);
    expect(signed('debit', 10)).toBe(-10);
  });

  test('owner gives 3000 cash, then cash income and expense move the balance', () => {
    const entries = [{ kind: 'add', amount: 3000 }];
    expect(cashBalanceOf(entries, [])).toBe(3000);
    expect(cashBalanceOf(entries, [{ direction: 'credit', amount: 500 }])).toBe(3500);
    expect(cashBalanceOf(entries, [{ direction: 'credit', amount: 500 }, { direction: 'debit', amount: 1200 }])).toBe(2300);
    // taking cash out (e.g. to deposit in a bank) lowers it
    expect(cashBalanceOf([...entries, { kind: 'withdraw', amount: 1000 }], [])).toBe(2000);
  });

  test('statement shows each entry with the balance after it, newest first', () => {
    const rows = [
      { id: 'c', entry_date: '2026-12-03', created_at: '3', direction: 'debit', amount: 5000 },
      { id: 'a', entry_date: '2026-12-01', created_at: '1', direction: 'credit', amount: 2000 },
      { id: 'b', entry_date: '2026-12-01', created_at: '2', direction: 'debit', amount: 500 },
    ];
    const out = withRunningBalance(10000, rows);
    expect(out.map((r) => r.id)).toEqual(['c', 'b', 'a']);
    expect(out.map((r) => r.balance_after)).toEqual([6500, 11500, 12000]);
    // the newest row's balance equals the account balance
    expect(out[0].balance_after).toBe(bankBalanceOf(10000, rows));
    expect(withRunningBalance(0, [])).toEqual([]);
  });

  test('spending more than the source holds is refused with the balance in the message', () => {
    expect(shortfallProblem({ balance: 3000, amount: 3000, label: 'cash in hand' })).toBeNull();
    expect(shortfallProblem({ balance: 3000, amount: 3000.01, label: 'cash in hand' })).toBe('Not enough cash in hand (₹3000.00)');
    expect(shortfallProblem({ balance: 250.5, amount: 400, label: 'balance in HDFC' })).toBe('Not enough balance in HDFC (₹250.50)');
  });
});
