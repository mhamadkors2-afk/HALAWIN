-- HALAWIN migration 0013: referral attribution and auditable rewards.
ALTER TABLE public.app_users
  ADD COLUMN IF NOT EXISTS referral_code text
    NOT NULL DEFAULT upper(substr(replace(gen_random_uuid()::text,'-',''),1,10));
ALTER TABLE public.app_users
  ADD COLUMN IF NOT EXISTS referred_by_user_id uuid
    REFERENCES public.app_users(id) ON DELETE SET NULL;
CREATE UNIQUE INDEX IF NOT EXISTS app_users_referral_code_uidx
  ON public.app_users(referral_code);
CREATE INDEX IF NOT EXISTS app_users_referred_by_idx
  ON public.app_users(referred_by_user_id) WHERE referred_by_user_id IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.referrals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  referrer_user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE RESTRICT,
  referred_user_id uuid NOT NULL UNIQUE REFERENCES public.app_users(id) ON DELETE RESTRICT,
  referral_code text NOT NULL,
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','qualified','rejected')),
  created_at timestamptz NOT NULL DEFAULT now(),
  qualified_at timestamptz,
  reviewed_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  review_note text,
  CHECK (referrer_user_id <> referred_user_id),
  CHECK ((status='pending' AND qualified_at IS NULL) OR (status<>'pending' AND qualified_at IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS referrals_referrer_created_idx
  ON public.referrals(referrer_user_id,created_at DESC);
CREATE INDEX IF NOT EXISTS referrals_status_created_idx
  ON public.referrals(status,created_at DESC);

CREATE TABLE IF NOT EXISTS public.referral_reward_settings (
  id smallint PRIMARY KEY CHECK (id=1),
  enabled boolean NOT NULL DEFAULT false,
  referrer_tokens bigint NOT NULL DEFAULT 0 CHECK (referrer_tokens>=0),
  referred_tokens bigint NOT NULL DEFAULT 0 CHECK (referred_tokens>=0),
  referrer_free_spins integer NOT NULL DEFAULT 0 CHECK (referrer_free_spins BETWEEN 0 AND 100),
  referred_free_spins integer NOT NULL DEFAULT 0 CHECK (referred_free_spins BETWEEN 0 AND 100),
  updated_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.referral_reward_settings(id) VALUES(1) ON CONFLICT(id) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.referral_reward_records (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  referral_id uuid NOT NULL REFERENCES public.referrals(id) ON DELETE RESTRICT,
  user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE RESTRICT,
  reward_type text NOT NULL CHECK (reward_type IN ('TOKENS','FREE_SPIN')),
  amount bigint NOT NULL CHECK (amount>0),
  ledger_transaction_id uuid REFERENCES public.ledger_transactions(id) ON DELETE RESTRICT,
  free_spin_id uuid REFERENCES public.user_free_spins(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(referral_id,user_id,reward_type),
  CHECK (
    (reward_type='TOKENS' AND ledger_transaction_id IS NOT NULL AND free_spin_id IS NULL)
    OR
    (reward_type='FREE_SPIN' AND free_spin_id IS NOT NULL AND ledger_transaction_id IS NULL)
  )
);
CREATE INDEX IF NOT EXISTS referral_reward_records_user_created_idx
  ON public.referral_reward_records(user_id,created_at DESC);
