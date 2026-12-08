-- Money always moves through a funding source:
--   cash                          -> Cash in hand (no bank)
--   bank_transfer / upi / gpay / other -> a company bank account
-- Cash in hand = owner top-ups − withdrawals ± every ledger entry paid in cash.

create table if not exists cash_entries (
  id uuid primary key default gen_random_uuid(),
  entry_date date not null default current_date,
  kind text not null check (kind in ('add','withdraw')),
  amount numeric(14,2) not null check (amount > 0),
  source_note text,
  created_by uuid references users(id),
  created_at timestamptz not null default now()
);
create index if not exists cash_entries_date on cash_entries (entry_date);

alter table cash_entries enable row level security;
drop policy if exists cash_entries_sel on cash_entries;
drop policy if exists cash_entries_ins on cash_entries;
create policy cash_entries_sel on cash_entries for select using (has_perm('accounts','view'));
create policy cash_entries_ins on cash_entries for insert with check (has_perm('accounts','create'));
-- Entries are an audit trail: no update or delete policy, so they are append-only.

-- A cash entry has no bank; every other method must name one.
-- NOT VALID keeps any rows entered before this migration; new rows are checked.
alter table financial_transactions
  add constraint fin_txn_funding_source check (
    (method = 'cash' and bank_account_id is null) or (method <> 'cash' and bank_account_id is not null)
  ) not valid;
create index if not exists fin_txn_bank on financial_transactions (bank_account_id);
