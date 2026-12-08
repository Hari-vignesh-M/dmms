/** Pure money rules for invoices, payments and payroll (unit-tested). */

const round2 = (n) => Math.round((Number(n) + Number.EPSILON) * 100) / 100;

/** Payments and advances add up; refunds take money back. */
function netPaid(payments = []) {
  return round2(payments.reduce((s, p) => s + (p.kind === 'refund' ? -Number(p.amount) : Number(p.amount)), 0));
}

/** pending → partial → paid, and "overdue" once past the due date with a balance. */
function invoiceStatus({ total, paid, dueDate, today, cancelled = false }) {
  if (cancelled) return 'cancelled';
  const t = Number(total);
  const p = Number(paid);
  if (p >= t) return 'paid';
  if (dueDate && dueDate < today) return 'overdue';
  return p > 0 ? 'partial' : 'pending';
}

const outstanding = (total, paid) => Math.max(0, round2(Number(total) - Number(paid)));

/** A payment may not push an invoice beyond its total, and a refund may not exceed what was paid. */
function validatePayment({ total, paid, amount, kind }) {
  if (kind === 'refund') return Number(amount) <= Number(paid) ? null : 'Refund is more than the amount paid';
  return Number(amount) <= outstanding(total, paid) + 0.0001 ? null : `Payment is more than the balance (${outstanding(total, paid)})`;
}

/** Net pay = basic + overtime − deductions (never below zero; the shortfall is reported). */
function computePayslip({ basic, overtime = 0, deductions = 0 }) {
  const gross = round2(Number(basic) + Number(overtime));
  const net = round2(gross - Number(deductions));
  return { basic_salary: round2(basic), overtime_amount: round2(overtime), deductions_total: round2(deductions), net_payable: Math.max(0, net), shortfall: net < 0 ? round2(-net) : 0 };
}

/** "2026-06" → { from: '2026-06-01', to: '2026-06-30' } */
function monthBounds(month) {
  const [y, m] = month.split('-').map(Number);
  return { from: `${month}-01`, to: new Date(Date.UTC(y, m, 0)).toISOString().slice(0, 10) };
}

const monthRe = /^\d{4}-(0[1-9]|1[0-2])$/;

/** Latest salary whose effective date is on or before [date]. */
function salaryOn(rows = [], date) {
  return rows.filter((r) => r.effective_from <= date).sort((a, b) => (a.effective_from < b.effective_from ? 1 : -1))[0] || null;
}

function invoiceNumber(date, seq) {
  return `INV-${date.slice(0, 7).replace('-', '')}-${String(seq).padStart(4, '0')}`;
}

// ───────────── Funding sources (cash in hand / bank accounts) ─────────────
const METHODS = ['cash', 'bank_transfer', 'upi', 'gpay', 'other'];

/** Cash needs no bank; every other method must say which bank account the money went through. */
function fundingProblem({ method, bankAccountId }) {
  if (method !== 'cash' && !bankAccountId) return 'Choose the bank account for this payment';
  return null;
}

/** Credits add, debits subtract. */
const signed = (direction, amount) => (direction === 'credit' ? 1 : -1) * Number(amount);

/** Bank balance = opening balance + credits − debits booked to that bank. */
function bankBalanceOf(opening, txns = []) {
  return round2(Number(opening) + txns.reduce((s, t) => s + signed(t.direction, t.amount), 0));
}

/** Cash in hand = owner top-ups − withdrawals + cash credits − cash debits. */
function cashBalanceOf(entries = [], txns = []) {
  const owner = entries.reduce((s, e) => s + (e.kind === 'add' ? 1 : -1) * Number(e.amount), 0);
  return round2(owner + txns.reduce((s, t) => s + signed(t.direction, t.amount), 0));
}

/**
 * Passbook view: rows ({entry_date, created_at, direction, amount, ...}) oldest first with the balance
 * after each one, returned newest first. [opening] is the balance before the first row.
 */
function withRunningBalance(opening, rows = []) {
  const asc = [...rows].sort((a, b) => (a.entry_date === b.entry_date ? String(a.created_at || '').localeCompare(String(b.created_at || '')) : String(a.entry_date).localeCompare(String(b.entry_date))));
  let bal = Number(opening);
  const out = asc.map((r) => {
    bal = round2(bal + signed(r.direction, r.amount));
    return { ...r, balance_after: bal };
  });
  return out.reverse();
}

/** Money going out may not exceed what the source holds. Returns a message or null. */
function shortfallProblem({ balance, amount, label }) {
  if (Number(amount) <= Number(balance) + 0.0001) return null;
  return `Not enough ${label} (₹${round2(balance).toFixed(2)})`;
}

module.exports = { round2, netPaid, invoiceStatus, outstanding, validatePayment, computePayslip, monthBounds, monthRe, salaryOn, invoiceNumber, METHODS, fundingProblem, signed, bankBalanceOf, cashBalanceOf, shortfallProblem, withRunningBalance };
