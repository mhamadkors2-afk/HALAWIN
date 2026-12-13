-- HALAWIN migration 0002: internal non-cash economy and immutable double-entry ledger.
-- No cash balance, cash withdrawal, real payment method, or payment gateway is created.

CREATE TABLE IF NOT EXISTS public.economy_units (
  code varchar(16) PRIMARY KEY,
  display_name varchar(40) NOT NULL,
  is_cash_equivalent boolean NOT NULL DEFAULT false,
  enabled boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT economy_units_non_cash_only CHECK (is_cash_equivalent = false)
);

INSERT INTO public.economy_units (code, display_name, is_cash_equivalent)
VALUES
  ('WALLET', 'الرصيد الداخلي', false),
  ('POINTS', 'نقاط المكافآت', false),
  ('TOKENS', 'توكنز المنصة', false)
ON CONFLICT (code) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.ledger_accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_user_id uuid REFERENCES neon_auth."user"(id) ON DELETE RESTRICT,
  account_code varchar(80),
  unit_code varchar(16) NOT NULL REFERENCES public.economy_units(code) ON DELETE RESTRICT,
  account_kind text NOT NULL CHECK (account_kind IN ('user', 'system')),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'locked', 'closed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT ledger_accounts_owner_shape CHECK (
    (account_kind = 'user' AND owner_user_id IS NOT NULL AND account_code IS NULL)
    OR
    (account_kind = 'system' AND owner_user_id IS NULL AND account_code IS NOT NULL)
  ),
  CONSTRAINT ledger_accounts_id_unit_uq UNIQUE (id, unit_code)
);

CREATE UNIQUE INDEX IF NOT EXISTS ledger_accounts_user_unit_uq
  ON public.ledger_accounts (owner_user_id, unit_code)
  WHERE owner_user_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS ledger_accounts_system_code_unit_uq
  ON public.ledger_accounts (account_code, unit_code)
  WHERE account_code IS NOT NULL;

CREATE INDEX IF NOT EXISTS ledger_accounts_owner_idx
  ON public.ledger_accounts (owner_user_id, unit_code);

INSERT INTO public.ledger_accounts (account_code, unit_code, account_kind)
VALUES
  ('platform_reserve', 'WALLET', 'system'),
  ('points_issuance', 'POINTS', 'system'),
  ('tokens_issuance', 'TOKENS', 'system')
ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS public.ledger_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  unit_code varchar(16) NOT NULL REFERENCES public.economy_units(code) ON DELETE RESTRICT,
  transaction_type varchar(60) NOT NULL,
  source_type varchar(60) NOT NULL,
  source_id text NOT NULL,
  idempotency_key varchar(160) NOT NULL UNIQUE,
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'posted', 'reversed')),
  actor_user_id uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  reverses_transaction_id uuid UNIQUE REFERENCES public.ledger_transactions(id) ON DELETE RESTRICT,
  metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
  created_at timestamptz NOT NULL DEFAULT now(),
  posted_at timestamptz,
  CONSTRAINT ledger_transactions_source_uq UNIQUE (source_type, source_id),
  CONSTRAINT ledger_transactions_id_unit_uq UNIQUE (id, unit_code),
  CONSTRAINT ledger_transactions_posted_at_shape CHECK (
    (status = 'draft' AND posted_at IS NULL)
    OR
    (status IN ('posted', 'reversed') AND posted_at IS NOT NULL)
  )
);

CREATE INDEX IF NOT EXISTS ledger_transactions_created_idx
  ON public.ledger_transactions (created_at DESC);

CREATE INDEX IF NOT EXISTS ledger_transactions_actor_created_idx
  ON public.ledger_transactions (actor_user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.ledger_entries (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  transaction_id uuid NOT NULL,
  account_id uuid NOT NULL,
  unit_code varchar(16) NOT NULL,
  side text NOT NULL CHECK (side IN ('debit', 'credit')),
  amount bigint NOT NULL CHECK (amount > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT ledger_entries_transaction_unit_fk
    FOREIGN KEY (transaction_id, unit_code)
    REFERENCES public.ledger_transactions (id, unit_code) ON DELETE RESTRICT,
  CONSTRAINT ledger_entries_account_unit_fk
    FOREIGN KEY (account_id, unit_code)
    REFERENCES public.ledger_accounts (id, unit_code) ON DELETE RESTRICT,
  CONSTRAINT ledger_entries_one_side_per_account_uq
    UNIQUE (transaction_id, account_id, side)
);

CREATE INDEX IF NOT EXISTS ledger_entries_transaction_idx
  ON public.ledger_entries (transaction_id);

CREATE INDEX IF NOT EXISTS ledger_entries_account_created_idx
  ON public.ledger_entries (account_id, created_at DESC);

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
        WHEN t.status = 'posted' AND e.side = 'credit' THEN e.amount
        WHEN t.status = 'posted' AND e.side = 'debit' THEN -e.amount
        ELSE 0
      END
    ),
    0
  )::bigint AS balance
FROM public.ledger_accounts a
LEFT JOIN public.ledger_entries e ON e.account_id = a.id
LEFT JOIN public.ledger_transactions t ON t.id = e.transaction_id
GROUP BY a.id, a.owner_user_id, a.account_code, a.unit_code, a.account_kind, a.status;
