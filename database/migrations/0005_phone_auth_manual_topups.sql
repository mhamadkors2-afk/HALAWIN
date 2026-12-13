-- HALAWIN migration 0005: Syrian phone accounts and manually approved token top-ups.
-- Customer identities are separated from Neon-managed administrator identities.
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE SCHEMA IF NOT EXISTS private_auth;
REVOKE ALL ON SCHEMA private_auth FROM PUBLIC;

CREATE TABLE IF NOT EXISTS public.app_users (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  phone_e164 varchar(16) NOT NULL UNIQUE,
  password_salt text NOT NULL,
  password_hash text NOT NULL,
  status text NOT NULL DEFAULT 'active'
    CHECK (status IN ('active','restricted','suspended','closed')),
  profile_completed boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.app_user_sessions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE CASCADE,
  jti uuid NOT NULL UNIQUE,
  expires_at timestamptz NOT NULL,
  revoked_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  last_seen_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS app_user_sessions_user_idx
  ON public.app_user_sessions(user_id, expires_at DESC);

CREATE TABLE IF NOT EXISTS private_auth.signing_keys (
  id smallint PRIMARY KEY CHECK (id = 1),
  secret bytea NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO private_auth.signing_keys(id, secret)
VALUES (1, gen_random_bytes(32))
ON CONFLICT (id) DO NOTHING;

-- Existing user-facing tables now reference app_users. Admin identities remain in neon_auth.
ALTER TABLE public.user_profiles DROP CONSTRAINT IF EXISTS user_profiles_user_id_fkey;
ALTER TABLE public.user_profiles
  ADD CONSTRAINT user_profiles_user_id_fkey
  FOREIGN KEY (user_id) REFERENCES public.app_users(id) ON DELETE CASCADE;
ALTER TABLE public.user_profiles
  ADD COLUMN IF NOT EXISTS first_name varchar(80),
  ADD COLUMN IF NOT EXISTS middle_name varchar(80),
  ADD COLUMN IF NOT EXISTS last_name varchar(80),
  ADD COLUMN IF NOT EXISTS birth_date date,
  ADD COLUMN IF NOT EXISTS gender text CHECK (gender IN ('male','female'));

ALTER TABLE public.user_devices DROP CONSTRAINT IF EXISTS user_devices_user_id_fkey;
ALTER TABLE public.user_devices ADD CONSTRAINT user_devices_user_id_fkey
  FOREIGN KEY (user_id) REFERENCES public.app_users(id) ON DELETE CASCADE;

ALTER TABLE public.user_blocks DROP CONSTRAINT IF EXISTS user_blocks_blocker_user_id_fkey;
ALTER TABLE public.user_blocks DROP CONSTRAINT IF EXISTS user_blocks_blocked_user_id_fkey;
ALTER TABLE public.user_blocks
  ADD CONSTRAINT user_blocks_blocker_user_id_fkey
  FOREIGN KEY (blocker_user_id) REFERENCES public.app_users(id) ON DELETE CASCADE,
  ADD CONSTRAINT user_blocks_blocked_user_id_fkey
  FOREIGN KEY (blocked_user_id) REFERENCES public.app_users(id) ON DELETE CASCADE;

ALTER TABLE public.notification_preferences DROP CONSTRAINT IF EXISTS notification_preferences_user_id_fkey;
ALTER TABLE public.notification_preferences
  ADD CONSTRAINT notification_preferences_user_id_fkey
  FOREIGN KEY (user_id) REFERENCES public.app_users(id) ON DELETE CASCADE;

ALTER TABLE public.ledger_accounts DROP CONSTRAINT IF EXISTS ledger_accounts_owner_user_id_fkey;
ALTER TABLE public.ledger_accounts
  ADD CONSTRAINT ledger_accounts_owner_user_id_fkey
  FOREIGN KEY (owner_user_id) REFERENCES public.app_users(id) ON DELETE RESTRICT;

ALTER TABLE public.live_room_comments DROP CONSTRAINT IF EXISTS live_room_comments_user_id_fkey;
ALTER TABLE public.live_room_comments
  ADD CONSTRAINT live_room_comments_user_id_fkey
  FOREIGN KEY (user_id) REFERENCES public.app_users(id) ON DELETE CASCADE;

ALTER TABLE public.live_room_reactions DROP CONSTRAINT IF EXISTS live_room_reactions_user_id_fkey;
ALTER TABLE public.live_room_reactions
  ADD CONSTRAINT live_room_reactions_user_id_fkey
  FOREIGN KEY (user_id) REFERENCES public.app_users(id) ON DELETE CASCADE;

ALTER TABLE public.live_room_gifts DROP CONSTRAINT IF EXISTS live_room_gifts_sender_user_id_fkey;
ALTER TABLE public.live_room_gifts
  ADD CONSTRAINT live_room_gifts_sender_user_id_fkey
  FOREIGN KEY (sender_user_id) REFERENCES public.app_users(id) ON DELETE RESTRICT;

ALTER TABLE public.quiz_attempts DROP CONSTRAINT IF EXISTS quiz_attempts_user_id_fkey;
ALTER TABLE public.quiz_attempts
  ADD CONSTRAINT quiz_attempts_user_id_fkey
  FOREIGN KEY (user_id) REFERENCES public.app_users(id) ON DELETE CASCADE;

ALTER TABLE public.contest_entries DROP CONSTRAINT IF EXISTS contest_entries_user_id_fkey;
ALTER TABLE public.contest_entries
  ADD CONSTRAINT contest_entries_user_id_fkey
  FOREIGN KEY (user_id) REFERENCES public.app_users(id) ON DELETE CASCADE;

ALTER TABLE public.user_task_progress DROP CONSTRAINT IF EXISTS user_task_progress_user_id_fkey;
ALTER TABLE public.user_task_progress
  ADD CONSTRAINT user_task_progress_user_id_fkey
  FOREIGN KEY (user_id) REFERENCES public.app_users(id) ON DELETE CASCADE;

ALTER TABLE public.user_notifications DROP CONSTRAINT IF EXISTS user_notifications_user_id_fkey;
ALTER TABLE public.user_notifications
  ADD CONSTRAINT user_notifications_user_id_fkey
  FOREIGN KEY (user_id) REFERENCES public.app_users(id) ON DELETE CASCADE;

ALTER TABLE public.ledger_transactions
  ADD COLUMN IF NOT EXISTS actor_customer_user_id uuid
  REFERENCES public.app_users(id) ON DELETE SET NULL;

CREATE TABLE IF NOT EXISTS public.token_topup_settings (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id = 1),
  price_syp_per_token bigint CHECK (price_syp_per_token IS NULL OR price_syp_per_token > 0),
  sham_cash_instructions text,
  sham_cash_payment_url text,
  enabled boolean NOT NULL DEFAULT false,
  updated_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.token_topup_settings(id) VALUES (1) ON CONFLICT (id) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.token_topup_orders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE RESTRICT,
  request_mode text NOT NULL CHECK (request_mode IN ('amount','tokens')),
  requested_amount_syp bigint CHECK (requested_amount_syp IS NULL OR requested_amount_syp > 0),
  requested_tokens bigint CHECK (requested_tokens IS NULL OR requested_tokens > 0),
  exchange_rate_syp_per_token bigint NOT NULL CHECK (exchange_rate_syp_per_token > 0),
  payable_amount_syp bigint NOT NULL CHECK (payable_amount_syp > 0),
  tokens_to_credit bigint NOT NULL CHECK (tokens_to_credit > 0),
  unconverted_amount_syp bigint NOT NULL DEFAULT 0 CHECK (unconverted_amount_syp >= 0),
  transfer_reference varchar(120) NOT NULL,
  user_note varchar(500),
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','approved','rejected','cancelled')),
  admin_note varchar(500),
  reviewed_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  ledger_transaction_id uuid UNIQUE REFERENCES public.ledger_transactions(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT token_topup_mode_shape CHECK (
    (request_mode='amount' AND requested_amount_syp IS NOT NULL AND requested_tokens IS NULL)
    OR
    (request_mode='tokens' AND requested_tokens IS NOT NULL AND requested_amount_syp IS NULL)
  ),
  CONSTRAINT token_topup_review_shape CHECK (
    (status='pending' AND reviewed_at IS NULL AND reviewed_by IS NULL)
    OR
    (status<>'pending' AND reviewed_at IS NOT NULL)
  )
);
CREATE UNIQUE INDEX IF NOT EXISTS token_topup_transfer_reference_uq
  ON public.token_topup_orders(transfer_reference);
CREATE INDEX IF NOT EXISTS token_topup_user_created_idx
  ON public.token_topup_orders(user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS token_topup_status_created_idx
  ON public.token_topup_orders(status, created_at DESC);

CREATE TABLE IF NOT EXISTS public.token_manual_adjustments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE RESTRICT,
  admin_user_id uuid NOT NULL REFERENCES neon_auth."user"(id) ON DELETE RESTRICT,
  token_amount bigint NOT NULL CHECK (token_amount > 0),
  reason varchar(500) NOT NULL CHECK (length(trim(reason)) > 0),
  idempotency_key varchar(160) NOT NULL UNIQUE,
  ledger_transaction_id uuid NOT NULL UNIQUE REFERENCES public.ledger_transactions(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS token_manual_adjustments_user_idx
  ON public.token_manual_adjustments(user_id, created_at DESC);

CREATE OR REPLACE FUNCTION public.prevent_ledger_entry_mutation()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  RAISE EXCEPTION 'ledger entries are immutable';
END;
$$;
DROP TRIGGER IF EXISTS ledger_entries_immutable ON public.ledger_entries;
CREATE TRIGGER ledger_entries_immutable
BEFORE UPDATE OR DELETE ON public.ledger_entries
FOR EACH ROW EXECUTE FUNCTION public.prevent_ledger_entry_mutation();

CREATE OR REPLACE FUNCTION public.prevent_posted_ledger_transaction_mutation()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF OLD.status IN ('posted','reversed') THEN
    RAISE EXCEPTION 'posted ledger transactions are immutable';
  END IF;
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS ledger_transactions_immutable ON public.ledger_transactions;
CREATE TRIGGER ledger_transactions_immutable
BEFORE UPDATE OR DELETE ON public.ledger_transactions
FOR EACH ROW EXECUTE FUNCTION public.prevent_posted_ledger_transaction_mutation();

INSERT INTO public.admin_permissions(code, description)
VALUES
 ('topups.read','Read token top-up requests'),
 ('topups.review','Approve or reject token top-up requests'),
 ('tokens.adjust','Manually issue tokens to customer accounts'),
 ('economy.settings','Manage token pricing and payment instructions')
ON CONFLICT (code) DO NOTHING;

INSERT INTO public.admin_role_permissions(role_id, permission_id)
SELECT r.id,p.id FROM public.admin_roles r
JOIN public.admin_permissions p ON p.code IN
 ('topups.read','topups.review','tokens.adjust','economy.settings')
WHERE r.code IN ('super_admin','finance_admin')
ON CONFLICT DO NOTHING;

CREATE INDEX IF NOT EXISTS ledger_transactions_customer_actor_idx
  ON public.ledger_transactions(actor_customer_user_id, created_at DESC)
  WHERE actor_customer_user_id IS NOT NULL;
