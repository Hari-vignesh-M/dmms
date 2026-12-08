const express = require('express');
const { z } = require('zod');
const { db } = require('../../lib/supabase');
const { asyncHandler, unwrap, pageParams, HttpError } = require('../../lib/http');
const { requirePerm } = require('../../middleware/authorize');
const { validate } = require('../../middleware/validate');
const { audit } = require('../../lib/audit');
const { encrypt, last4 } = require('../../lib/crypto');
const { netPaid, invoiceStatus, outstanding, validatePayment, round2, invoiceNumber, monthBounds, monthRe, METHODS, withRunningBalance } = require('../../lib/finance');
const { fundingSources, cashBalance, resolveFunding } = require('../../lib/ledger');

const r = express.Router();
const today = () => new Date().toISOString().slice(0, 10);
const INVOICE_SELECT = '*, client:clients(id, business_name, client_code), payments:client_payments(id, amount, kind, method, transaction_ref, paid_on)';

const present = (inv) => {
  const paid = netPaid(inv.payments);
  return { ...inv, paid, balance: outstanding(inv.total_amount, paid) };
};

/** Statuses are stored, but "overdue" depends on today's date, so refresh before reading. */
async function refreshOverdue() {
  await db().from('invoices').update({ status: 'overdue' }).in('status', ['pending', 'partial']).lt('due_date', today());
}

/** Keep the client card (collected / pending) in step with invoices. */
async function syncClient(clientId) {
  const invs = unwrap(await db().from('invoices').select('total_amount, status, payments:client_payments(amount, kind)').eq('client_id', clientId).neq('status', 'cancelled'));
  const collected = round2(invs.reduce((s, i) => s + netPaid(i.payments), 0));
  const pending = round2(invs.reduce((s, i) => s + outstanding(i.total_amount, netPaid(i.payments)), 0));
  await db().from('clients').update({ collected_amount: collected, pending_amount: pending }).eq('id', clientId);
}

// ───────────── Invoices ─────────────
r.get('/invoices', requirePerm('accounts', 'view'), asyncHandler(async (req, res) => {
  await refreshOverdue();
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('invoices').select(INVOICE_SELECT, { count: 'exact' });
  for (const f of ['status', 'client_id']) if (req.query[f]) q = q.eq(f, req.query[f]);
  const term = String(req.query.search || '').trim().replace(/[,()%]/g, ' ');
  if (term) q = q.ilike('invoice_number', `%${term}%`);
  const { data, error, count } = await q.order('invoice_date', { ascending: false }).range(from, to);
  res.json({ items: unwrap({ data, error }).map(present), total: count ?? 0, page, pageSize });
}));

r.get('/invoices/:id', requirePerm('accounts', 'view'), asyncHandler(async (req, res) => {
  res.json(present(unwrap(await db().from('invoices').select(INVOICE_SELECT).eq('id', req.params.id).maybeSingle(), 'Invoice not found')));
}));

const invoiceSchema = z.object({
  client_id: z.string().uuid(),
  project_id: z.string().uuid().optional().nullable(),
  package_amount: z.number().min(0).max(1e9).default(0),
  total_amount: z.number().positive().max(1e9),
  invoice_date: z.string().date().optional(),
  due_date: z.string().date().optional().nullable(),
}).refine((v) => !v.due_date || v.due_date >= (v.invoice_date || today()), { message: 'Due date must be on or after the invoice date', path: ['due_date'] });

r.post('/invoices', requirePerm('accounts', 'create'), validate(invoiceSchema), asyncHandler(async (req, res) => {
  const date = req.body.invoice_date || today();
  const prefix = `INV-${date.slice(0, 7).replace('-', '')}-`;
  let row;
  for (let attempt = 0; attempt < 3 && !row; attempt += 1) {
    const { count } = await db().from('invoices').select('id', { count: 'exact', head: true }).like('invoice_number', `${prefix}%`);
    const { data, error } = await db().from('invoices').insert({ ...req.body, invoice_date: date, invoice_number: invoiceNumber(date, (count ?? 0) + 1 + attempt) }).select(INVOICE_SELECT).single();
    if (!error) row = data;
    else if (error.code !== '23505') unwrap({ data: null, error });
  }
  if (!row) throw new HttpError(409, 'Could not allocate an invoice number. Please retry.');
  await syncClient(row.client_id);
  await audit(req, { action: 'create', entity: 'invoice', entityId: row.id, after: { invoice_number: row.invoice_number, total_amount: row.total_amount } });
  res.status(201).json(present(row));
}));

const invoiceUpdate = z.object({ total_amount: z.number().positive().max(1e9), due_date: z.string().date().optional().nullable(), package_amount: z.number().min(0).max(1e9).optional() }).partial().strict();

r.put('/invoices/:id', requirePerm('accounts', 'edit'), validate(invoiceUpdate), asyncHandler(async (req, res) => {
  const before = present(unwrap(await db().from('invoices').select(INVOICE_SELECT).eq('id', req.params.id).maybeSingle(), 'Invoice not found'));
  if (before.status === 'cancelled') throw new HttpError(409, 'A cancelled invoice cannot be edited');
  const total = req.body.total_amount ?? before.total_amount;
  if (total < before.paid) throw new HttpError(400, `Total cannot be less than the ${before.paid} already received`);
  const due = req.body.due_date === undefined ? before.due_date : req.body.due_date;
  const status = invoiceStatus({ total, paid: before.paid, dueDate: due, today: today() });
  const row = unwrap(await db().from('invoices').update({ ...req.body, status }).eq('id', before.id).select(INVOICE_SELECT).single());
  await syncClient(row.client_id);
  await audit(req, { action: 'update', entity: 'invoice', entityId: row.id, before: { total_amount: before.total_amount, due_date: before.due_date }, after: req.body });
  res.json(present(row));
}));

r.patch('/invoices/:id/cancel', requirePerm('accounts', 'edit'), asyncHandler(async (req, res) => {
  const inv = present(unwrap(await db().from('invoices').select(INVOICE_SELECT).eq('id', req.params.id).maybeSingle(), 'Invoice not found'));
  if (inv.paid > 0) throw new HttpError(409, 'This invoice has payments. Refund them first, then cancel.');
  const row = unwrap(await db().from('invoices').update({ status: 'cancelled' }).eq('id', inv.id).select(INVOICE_SELECT).single());
  await syncClient(row.client_id);
  await audit(req, { action: 'cancel', entity: 'invoice', entityId: inv.id });
  res.json(present(row));
}));

// ───────────── Payments ─────────────
const paymentSchema = z.object({
  amount: z.number().positive().max(1e9),
  kind: z.enum(['payment', 'advance', 'refund']).default('payment'),
  method: z.enum(METHODS).default('bank_transfer'),
  transaction_ref: z.string().trim().max(80).optional().nullable(),
  paid_on: z.string().date().optional(),
  bank_account_id: z.string().uuid().optional().nullable(),
});

r.post('/invoices/:id/payments', requirePerm('accounts', 'create'), validate(paymentSchema), asyncHandler(async (req, res) => {
  const inv = present(unwrap(await db().from('invoices').select(INVOICE_SELECT).eq('id', req.params.id).maybeSingle(), 'Invoice not found'));
  if (inv.status === 'cancelled') throw new HttpError(409, 'This invoice is cancelled');
  const problem = validatePayment({ total: inv.total_amount, paid: inv.paid, amount: req.body.amount, kind: req.body.kind });
  if (problem) throw new HttpError(400, problem);
  const { bank_account_id, ...pay } = req.body;
  // Cash needs no bank; UPI / GPay / bank transfer must name the account. Refunds also need enough balance.
  const fundingBank = await resolveFunding({ method: pay.method, bank_account_id, amount: pay.amount, outflow: pay.kind === 'refund' });
  const paidOn = pay.paid_on || today();
  const row = unwrap(await db().from('client_payments').insert({ ...pay, paid_on: paidOn, invoice_id: inv.id }).select('*').single());
  const paid = round2(inv.paid + (req.body.kind === 'refund' ? -req.body.amount : req.body.amount));
  const status = invoiceStatus({ total: inv.total_amount, paid, dueDate: inv.due_date, today: today() });
  unwrap(await db().from('invoices').update({ status }).eq('id', inv.id));
  unwrap(await db().from('financial_transactions').insert({
    txn_date: paidOn, description: `${req.body.kind === 'refund' ? 'Refund' : 'Payment'} · ${inv.invoice_number} · ${inv.client?.business_name ?? ''}`,
    party_type: 'client', party_id: inv.client_id, direction: req.body.kind === 'refund' ? 'debit' : 'credit', amount: req.body.amount,
    method: req.body.method, transaction_ref: req.body.transaction_ref ?? null, bank_account_id: fundingBank, created_by: req.auth.userId,
  }));
  await syncClient(inv.client_id);
  await audit(req, { action: req.body.kind === 'refund' ? 'refund' : 'payment', entity: 'invoice', entityId: inv.id, after: { amount: req.body.amount, kind: req.body.kind, status } });
  res.status(201).json({ payment: row, invoice_status: status, balance: outstanding(inv.total_amount, paid) });
}));

// ───────────── Ledger (income / expenses) ─────────────
r.get('/transactions', requirePerm('accounts', 'view'), asyncHandler(async (req, res) => {
  const { page, pageSize, from, to } = pageParams(req.query);
  let q = db().from('financial_transactions').select('*, bank:company_bank_accounts(id, bank_name, account_last4)', { count: 'exact' });
  if (['credit', 'debit'].includes(req.query.direction)) q = q.eq('direction', req.query.direction);
  if (monthRe.test(req.query.month || '')) { const b = monthBounds(req.query.month); q = q.gte('txn_date', b.from).lte('txn_date', b.to); }
  const term = String(req.query.search || '').trim().replace(/[,()%]/g, ' ');
  if (term) q = q.ilike('description', `%${term}%`);
  const { data, error, count } = await q.order('txn_date', { ascending: false }).order('created_at', { ascending: false }).range(from, to);
  res.json({ items: unwrap({ data, error }), total: count ?? 0, page, pageSize });
}));

const txnSchema = z.object({
  direction: z.enum(['credit', 'debit']),
  amount: z.number().positive().max(1e10),
  description: z.string().trim().min(3).max(200),
  txn_date: z.string().date().optional(),
  party_type: z.enum(['client', 'vendor', 'employee', 'other']).optional().nullable(),
  method: z.enum(METHODS).default('cash'),
  transaction_ref: z.string().trim().max(80).optional().nullable(),
  remarks: z.string().trim().max(500).optional().nullable(),
  bank_account_id: z.string().uuid().optional().nullable(),
});

r.post('/transactions', requirePerm('accounts', 'create'), validate(txnSchema), asyncHandler(async (req, res) => {
  const bankId = await resolveFunding({ method: req.body.method, bank_account_id: req.body.bank_account_id, amount: req.body.amount, outflow: req.body.direction === 'debit' });
  const row = unwrap(await db().from('financial_transactions').insert({ ...req.body, bank_account_id: bankId, created_by: req.auth.userId }).select('*').single());
  await audit(req, { action: 'create', entity: 'transaction', entityId: row.id, after: { direction: row.direction, amount: row.amount, description: row.description } });
  res.status(201).json(row);
}));

// ───────────── Cash in hand ─────────────
// Where money can come from / go to: active banks and cash, with live balances (for the entry forms).
r.get('/funding-sources', requirePerm('accounts', 'view'), asyncHandler(async (_req, res) => {
  res.json(await fundingSources());
}));

r.get('/cash', requirePerm('accounts', 'view'), asyncHandler(async (_req, res) => {
  const [entries, txns] = await Promise.all([
    db().from('cash_entries').select('id, entry_date, kind, amount, source_note, created_at'),
    db().from('financial_transactions').select('id, txn_date, description, direction, amount, created_at').eq('method', 'cash'),
  ]);
  const all = [
    ...unwrap(entries).map((e) => ({ id: 'ce-' + e.id, entry_date: e.entry_date, description: (e.kind === 'add' ? 'Cash added' : 'Cash taken out') + (e.source_note ? ': ' + e.source_note : ''), direction: e.kind === 'add' ? 'credit' : 'debit', amount: e.amount, source: 'owner', created_at: e.created_at })),
    ...unwrap(txns).map((t) => ({ id: t.id, entry_date: t.txn_date, description: t.description, direction: t.direction, amount: t.amount, source: 'ledger', created_at: t.created_at })),
  ];
  // Cash starts at zero: the balance after each line is what was in the till at that point.
  const book = withRunningBalance(0, all);
  const totalIn = round2(all.filter((i) => i.direction === 'credit').reduce((s2, i) => s2 + Number(i.amount), 0));
  const totalOut = round2(all.filter((i) => i.direction === 'debit').reduce((s2, i) => s2 + Number(i.amount), 0));
  res.json({ balance: round2(totalIn - totalOut), total_in: totalIn, total_out: totalOut, items: book.slice(0, 200) });
}));

const cashSchema = z.object({
  kind: z.enum(['add', 'withdraw'], { message: 'kind must be add or withdraw' }),
  amount: z.number({ message: 'Amount must be greater than zero' }).positive('Amount must be greater than zero').max(1e10),
  note: z.string().trim().max(200).optional().nullable(),
  entry_date: z.string().date().optional(),
});

// "Owner gave ₹3000" = add. Taking cash out (e.g. depositing it in the bank) = withdraw.
r.post('/cash', requirePerm('accounts', 'create'), validate(cashSchema), asyncHandler(async (req, res) => {
  const { kind, amount, note, entry_date } = req.body;
  if (kind === 'withdraw') await resolveFunding({ method: 'cash', amount, outflow: true });
  const row = unwrap(await db().from('cash_entries').insert({ kind, amount, source_note: note || null, entry_date: entry_date || today(), created_by: req.auth.userId }).select('*').single());
  await audit(req, { action: kind === 'add' ? 'cash_add' : 'cash_withdraw', entity: 'cash_entry', entityId: row.id, after: { kind, amount, note: note || null } });
  res.status(201).json(row);
}));

// ───────────── Company bank accounts (separate permission; number never returned) ─────────────
r.get('/bank-accounts', requirePerm('finance_bank', 'view'), asyncHandler(async (_req, res) => {
  const accounts = unwrap(await db().from('company_bank_accounts').select('id, bank_name, account_holder, account_last4, ifsc_code, branch, account_type, opening_balance, is_active').order('created_at'));
  const txns = unwrap(await db().from('financial_transactions').select('bank_account_id, direction, amount').not('bank_account_id', 'is', null));
  res.json(accounts.map((a) => {
    const delta = txns.filter((t) => t.bank_account_id === a.id).reduce((s, t) => s + (t.direction === 'credit' ? 1 : -1) * Number(t.amount), 0);
    return { ...a, account_number_masked: a.account_last4 ? `•••• ${a.account_last4}` : null, current_balance: round2(Number(a.opening_balance) + delta) };
  }));
}));

// Passbook for one bank: opening balance, every credit and debit booked to it, and the balance after each.
r.get('/bank-accounts/:id/statement', requirePerm('finance_bank', 'view'), asyncHandler(async (req, res) => {
  const acc = unwrap(await db().from('company_bank_accounts').select('id, bank_name, account_holder, account_last4, opening_balance, is_active').eq('id', req.params.id).maybeSingle(), 'Bank account not found');
  const txns = unwrap(await db().from('financial_transactions').select('id, txn_date, description, direction, amount, method, transaction_ref, created_at').eq('bank_account_id', acc.id));
  const rows = txns.map((t) => ({ id: t.id, entry_date: t.txn_date, description: t.description, direction: t.direction, amount: t.amount, method: t.method, transaction_ref: t.transaction_ref, created_at: t.created_at }));
  const totalIn = round2(rows.filter((i) => i.direction === 'credit').reduce((s2, i) => s2 + Number(i.amount), 0));
  const totalOut = round2(rows.filter((i) => i.direction === 'debit').reduce((s2, i) => s2 + Number(i.amount), 0));
  res.json({
    account: { id: acc.id, bank_name: acc.bank_name, account_holder: acc.account_holder, account_last4: acc.account_last4, is_active: acc.is_active },
    opening_balance: round2(acc.opening_balance), total_in: totalIn, total_out: totalOut, balance: round2(Number(acc.opening_balance) + totalIn - totalOut),
    items: withRunningBalance(acc.opening_balance, rows).slice(0, 500),
  });
}));

const bankSchema = z.object({
  bank_name: z.string().trim().min(2).max(80),
  account_holder: z.string().trim().min(2).max(120),
  account_number: z.string().trim().regex(/^\d{6,20}$/, 'Account number must be 6–20 digits'),
  ifsc_code: z.string().trim().toUpperCase().regex(/^[A-Z]{4}0[A-Z0-9]{6}$/, 'Invalid IFSC code').optional().nullable(),
  branch: z.string().trim().max(80).optional().nullable(),
  account_type: z.enum(['current', 'savings', 'cash_credit', 'other']).optional().nullable(),
  opening_balance: z.number().min(-1e10).max(1e10).default(0),
});

r.post('/bank-accounts', requirePerm('finance_bank', 'edit'), validate(bankSchema), asyncHandler(async (req, res) => {
  const { account_number, ...rest } = req.body;
  const row = unwrap(await db().from('company_bank_accounts').insert({ ...rest, account_number_enc: encrypt(account_number), account_last4: last4(account_number), current_balance: rest.opening_balance }).select('id, bank_name, account_last4').single());
  await audit(req, { action: 'create', entity: 'bank_account', entityId: row.id, after: { bank_name: row.bank_name, account_last4: row.account_last4 } });
  res.status(201).json(row);
}));

r.patch('/bank-accounts/:id/active', requirePerm('finance_bank', 'edit'), validate(z.object({ is_active: z.boolean() })), asyncHandler(async (req, res) => {
  const row = unwrap(await db().from('company_bank_accounts').update({ is_active: req.body.is_active }).eq('id', req.params.id).select('id, is_active').single());
  await audit(req, { action: req.body.is_active ? 'activate' : 'deactivate', entity: 'bank_account', entityId: row.id });
  res.json(row);
}));

// ───────────── Summary ─────────────
r.get('/summary', requirePerm('accounts', 'view'), asyncHandler(async (req, res) => {
  await refreshOverdue();
  const month = monthRe.test(req.query.month || '') ? req.query.month : today().slice(0, 7);
  const b = monthBounds(month);
  const [txns, invs] = await Promise.all([
    db().from('financial_transactions').select('txn_date, direction, amount').gte('txn_date', `${shiftMonth(month, -5)}-01`).lte('txn_date', b.to),
    db().from('invoices').select('total_amount, status, due_date, client:clients(id, business_name), payments:client_payments(amount, kind)').neq('status', 'cancelled'),
  ]);
  const rows = unwrap(txns);
  const inMonth = rows.filter((t) => t.txn_date >= b.from && t.txn_date <= b.to);
  const sum = (list, dir) => round2(list.filter((t) => t.direction === dir).reduce((s, t) => s + Number(t.amount), 0));
  const open = unwrap(invs).map((i) => ({ ...i, balance: outstanding(i.total_amount, netPaid(i.payments)) })).filter((i) => i.balance > 0);
  const byClient = {};
  open.forEach((i) => { const n = i.client?.business_name ?? '—'; byClient[n] = round2((byClient[n] || 0) + i.balance); });
  const trend = [];
  for (let k = -5; k <= 0; k += 1) {
    const m = shiftMonth(month, k);
    const list = rows.filter((t) => t.txn_date.startsWith(m));
    trend.push({ month: m, income: sum(list, 'credit'), expenses: sum(list, 'debit') });
  }
  const funds = await fundingSources();
  res.json({
    month,
    cash_balance: funds.cash_balance,
    bank_balance_total: round2(funds.banks.reduce((s, b) => s + b.current_balance, 0)),
    income: sum(inMonth, 'credit'),
    expenses: sum(inMonth, 'debit'),
    net: round2(sum(inMonth, 'credit') - sum(inMonth, 'debit')),
    outstanding: round2(open.reduce((s, i) => s + i.balance, 0)),
    overdue_count: open.filter((i) => i.status === 'overdue').length,
    overdue_amount: round2(open.filter((i) => i.status === 'overdue').reduce((s, i) => s + i.balance, 0)),
    top_pending_clients: Object.entries(byClient).map(([name, value]) => ({ name, value })).sort((a, b2) => b2.value - a.value).slice(0, 5),
    trend,
  });
}));

function shiftMonth(month, by) {
  const [y, m] = month.split('-').map(Number);
  const d = new Date(Date.UTC(y, m - 1 + by, 1));
  return d.toISOString().slice(0, 7);
}

module.exports = r;
