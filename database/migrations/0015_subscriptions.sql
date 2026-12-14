-- HALAWIN migration 0015: token-funded subscriptions and entitlement periods.
CREATE TABLE IF NOT EXISTS public.subscription_plans (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  title text NOT NULL,
  description text,
  duration_days integer NOT NULL CHECK(duration_days BETWEEN 1 AND 3650),
  token_price bigint NOT NULL CHECK(token_price>=0),
  free_spins integer NOT NULL DEFAULT 0 CHECK(free_spins BETWEEN 0 AND 100),
  benefits jsonb NOT NULL DEFAULT '[]'::jsonb,
  is_active boolean NOT NULL DEFAULT false,
  starts_at timestamptz,
  ends_at timestamptz,
  created_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  updated_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK(ends_at IS NULL OR starts_at IS NULL OR ends_at>starts_at)
);
CREATE INDEX IF NOT EXISTS subscription_plans_active_idx
  ON public.subscription_plans(is_active,starts_at,ends_at);

CREATE TABLE IF NOT EXISTS public.user_subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE RESTRICT,
  plan_id uuid NOT NULL REFERENCES public.subscription_plans(id) ON DELETE RESTRICT,
  status text NOT NULL DEFAULT 'active' CHECK(status IN ('active','expired','cancelled')),
  plan_code_snapshot text NOT NULL,
  plan_title_snapshot text NOT NULL,
  token_cost bigint NOT NULL CHECK(token_cost>=0),
  starts_at timestamptz NOT NULL DEFAULT now(),
  ends_at timestamptz NOT NULL,
  cancelled_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK(ends_at>starts_at)
);
CREATE INDEX IF NOT EXISTS user_subscriptions_user_status_idx
  ON public.user_subscriptions(user_id,status,ends_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS user_subscriptions_one_active_per_user
  ON public.user_subscriptions(user_id) WHERE status='active';

CREATE TABLE IF NOT EXISTS public.subscription_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  subscription_id uuid NOT NULL REFERENCES public.user_subscriptions(id) ON DELETE RESTRICT,
  user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE RESTRICT,
  token_amount bigint NOT NULL CHECK(token_amount>=0),
  ledger_transaction_id uuid REFERENCES public.ledger_transactions(id) ON DELETE RESTRICT,
  idempotency_key text NOT NULL,
  status text NOT NULL CHECK(status IN ('posted','reversed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(user_id,idempotency_key)
);
CREATE INDEX IF NOT EXISTS subscription_transactions_user_created_idx
  ON public.subscription_transactions(user_id,created_at DESC);
