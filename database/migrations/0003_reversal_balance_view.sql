-- HALAWIN migration 0003: keep original posted entries in balances after reversal.
-- A reversal is a compensating transaction, not deletion of the original accounting event.

CREATE OR REPLACE VIEW public.ledger_account_balances AS
SELECT
  a.id AS account_id,
  a.owner_user_id,
  a.account_code,
  a.unit_code,
  a.account_kind,
  a.status AS account_status,
  COALESCE(
    SUM(
      CASE
        WHEN t.status IN ('posted', 'reversed') AND e.side = 'credit' THEN e.amount
        WHEN t.status IN ('posted', 'reversed') AND e.side = 'debit' THEN -e.amount
        ELSE 0
      END
    ),
    0
  )::bigint AS balance
FROM public.ledger_accounts a
LEFT JOIN public.ledger_entries e ON e.account_id = a.id
LEFT JOIN public.ledger_transactions t ON t.id = e.transaction_id
GROUP BY a.id, a.owner_user_id, a.account_code, a.unit_code, a.account_kind, a.status;
