const { db } = require('./supabase');
const { unwrap, HttpError } = require('./http');
const { round2, fundingProblem, bankBalanceOf, cashBalanceOf, shortfallProblem } = require('./finance');

/** Every cash-method ledger row plus owner top-ups/withdrawals. */
async function cashBalance() {
  const [entries, txns] = await Promise.all([
    db().from('cash_entries').select('kind, amount'),
    db().from('financial_transactions').select('direction, amount').eq('method', 'cash'),
  ]);
  return cashBalanceOf(unwrap(entries), unwrap(txns));
}

async function bankBalance(account) {
  const txns = unwrap(await db().from('financial_transactions').select('direction, amount').eq('bank_account_id', account.id));
  return bankBalanceOf(account.opening_balance, txns);
}

/** Active banks with live balances + cash in hand. */
async function fundingSources() {
  const banks = unwrap(await db().from('company_bank_accounts').select('id, bank_name, account_last4, opening_balance').eq('is_active', true).order('created_at'));
  const txns = unwrap(await db().from('financial_transactions').select('bank_account_id, direction, amount').not('bank_account_id', 'is', null));
  return {
    cash_balance: await cashBalance(),
    banks: banks.map((b) => ({ id: b.id, bank_name: b.bank_name, account_last4: b.account_last4, current_balance: bankBalanceOf(b.opening_balance, txns.filter((t) => t.bank_account_id === b.id)) })),
  };
}

/**
 * Validates where money is coming from / going to and returns the bank_account_id to store
 * (null for cash). [outflow] is true when money leaves the company: the source must cover it.
 */
async function resolveFunding({ method, bank_account_id, amount, outflow }) {
  if (method === 'cash') {
    if (outflow) {
      const problem = shortfallProblem({ balance: await cashBalance(), amount, label: 'cash in hand' });
      if (problem) throw new HttpError(400, problem);
    }
    return null;
  }
  const missing = fundingProblem({ method, bankAccountId: bank_account_id });
  if (missing) throw new HttpError(400, missing);
  const { data } = await db().from('company_bank_accounts').select('id, bank_name, opening_balance, is_active').eq('id', bank_account_id).maybeSingle();
  if (!data) throw new HttpError(400, 'Bank account not found');
  if (!data.is_active) throw new HttpError(400, 'That bank account is inactive');
  if (outflow) {
    const problem = shortfallProblem({ balance: await bankBalance(data), amount, label: `balance in ${data.bank_name}` });
    if (problem) throw new HttpError(400, problem);
  }
  return data.id;
}

module.exports = { cashBalance, bankBalance, fundingSources, resolveFunding, round2 };
