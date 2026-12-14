-- HALAWIN migration 0010: non-withdrawable SYP wallet credit and wallet-to-token conversion.
UPDATE public.economy_units
SET display_name='رصيد الشحن (ل.س)'
WHERE code='WALLET';

ALTER TABLE public.token_topup_orders
  ADD COLUMN IF NOT EXISTS credit_unit_code text NOT NULL DEFAULT 'TOKENS'
    CHECK (credit_unit_code IN ('WALLET','TOKENS')),
  ADD COLUMN IF NOT EXISTS wallet_amount_syp bigint NOT NULL DEFAULT 0
    CHECK (wallet_amount_syp >= 0);

ALTER TABLE public.token_topup_orders
  DROP CONSTRAINT IF EXISTS token_topup_orders_tokens_to_credit_check;
ALTER TABLE public.token_topup_orders
  ADD CONSTRAINT token_topup_orders_tokens_to_credit_nonnegative
  CHECK (tokens_to_credit >= 0);
ALTER TABLE public.token_topup_orders
  ADD CONSTRAINT token_topup_credit_shape CHECK (
    (credit_unit_code='WALLET' AND wallet_amount_syp>0 AND tokens_to_credit=0)
    OR
    (credit_unit_code='TOKENS' AND wallet_amount_syp=0 AND tokens_to_credit>0)
  );

CREATE TABLE IF NOT EXISTS public.wallet_token_conversions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE RESTRICT,
  wallet_amount_syp bigint NOT NULL CHECK (wallet_amount_syp > 0),
  exchange_rate_syp_per_token bigint NOT NULL CHECK (exchange_rate_syp_per_token > 0),
  tokens_credited bigint NOT NULL CHECK (tokens_credited > 0),
  wallet_ledger_transaction_id uuid NOT NULL UNIQUE REFERENCES public.ledger_transactions(id) ON DELETE RESTRICT,
  token_ledger_transaction_id uuid NOT NULL UNIQUE REFERENCES public.ledger_transactions(id) ON DELETE RESTRICT,
  idempotency_key varchar(160) NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS wallet_token_conversions_user_idx
  ON public.wallet_token_conversions(user_id,created_at DESC);
