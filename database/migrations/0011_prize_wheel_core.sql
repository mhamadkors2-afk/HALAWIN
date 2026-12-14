-- HALAWIN migration 0011: server-authoritative prize wheel and prize claims.
INSERT INTO public.ledger_accounts(account_code,unit_code,account_kind)
VALUES ('platform_reserve','TOKENS','system')
ON CONFLICT DO NOTHING;

CREATE TABLE IF NOT EXISTS public.wheel_probability_versions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version_number integer NOT NULL UNIQUE CHECK (version_number > 0),
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','current','archived')),
  notes varchar(500),
  created_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  activated_at timestamptz
);

CREATE TABLE IF NOT EXISTS public.wheel_prize_inventory (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code varchar(60) NOT NULL UNIQUE,
  title varchar(160) NOT NULL,
  category text NOT NULL CHECK (category IN ('physical','coupon','other')),
  estimated_value_syp bigint NOT NULL DEFAULT 0 CHECK (estimated_value_syp >= 0),
  unit_cost_syp bigint NOT NULL DEFAULT 0 CHECK (unit_cost_syp >= 0),
  stock_total integer CHECK (stock_total IS NULL OR stock_total >= 0),
  stock_remaining integer NOT NULL DEFAULT 0 CHECK (stock_remaining >= 0),
  funding_source text NOT NULL DEFAULT 'admin' CHECK (funding_source IN ('admin','sponsor','shared')),
  sponsor_name varchar(160),
  image_url text,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (stock_total IS NULL OR stock_remaining <= stock_total),
  CHECK (funding_source <> 'sponsor' OR sponsor_name IS NOT NULL)
);

CREATE TABLE IF NOT EXISTS public.wheel_segments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  version_id uuid NOT NULL REFERENCES public.wheel_probability_versions(id) ON DELETE RESTRICT,
  code varchar(60) NOT NULL,
  label varchar(120) NOT NULL,
  prize_type text NOT NULL CHECK (prize_type IN
    ('TOKENS','POINTS','WALLET_CREDIT','PHYSICAL','COUPON','SUBSCRIPTION','FREE_SPIN','NO_PRIZE')),
  prize_value bigint NOT NULL DEFAULT 0 CHECK (prize_value >= 0),
  probability_bps integer NOT NULL CHECK (probability_bps BETWEEN 0 AND 10000),
  inventory_id uuid REFERENCES public.wheel_prize_inventory(id) ON DELETE RESTRICT,
  image_url text,
  is_active boolean NOT NULL DEFAULT true,
  starts_at timestamptz,
  ends_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(version_id,code),
  CHECK (ends_at IS NULL OR starts_at IS NULL OR ends_at > starts_at),
  CHECK ((prize_type='PHYSICAL' AND inventory_id IS NOT NULL)
      OR (prize_type<>'PHYSICAL' AND inventory_id IS NULL)),
  CHECK ((prize_type='NO_PRIZE' AND prize_value=0)
      OR (prize_type<>'NO_PRIZE' AND prize_value>0))
);
CREATE INDEX IF NOT EXISTS wheel_segments_version_active_idx
  ON public.wheel_segments(version_id,is_active,probability_bps);

CREATE TABLE IF NOT EXISTS public.wheel_configs (
  id smallint PRIMARY KEY DEFAULT 1 CHECK (id=1),
  title varchar(120) NOT NULL DEFAULT 'عجلة جوائز HALAWIN',
  enabled boolean NOT NULL DEFAULT false,
  token_cost bigint NOT NULL DEFAULT 0 CHECK (token_cost >= 0),
  daily_free_spins integer NOT NULL DEFAULT 0 CHECK (daily_free_spins BETWEEN 0 AND 100),
  current_version_id uuid REFERENCES public.wheel_probability_versions(id) ON DELETE RESTRICT,
  updated_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO public.wheel_configs(id) VALUES(1) ON CONFLICT(id) DO NOTHING;

CREATE TABLE IF NOT EXISTS public.wheel_spins (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE RESTRICT,
  version_id uuid NOT NULL REFERENCES public.wheel_probability_versions(id) ON DELETE RESTRICT,
  segment_id uuid NOT NULL REFERENCES public.wheel_segments(id) ON DELETE RESTRICT,
  free_spin_source text NOT NULL CHECK (free_spin_source IN ('granted','daily','tokens')),
  token_cost bigint NOT NULL DEFAULT 0 CHECK (token_cost >= 0),
  result_snapshot jsonb NOT NULL,
  idempotency_key varchar(160) NOT NULL,
  cost_ledger_transaction_id uuid REFERENCES public.ledger_transactions(id) ON DELETE RESTRICT,
  prize_ledger_transaction_id uuid REFERENCES public.ledger_transactions(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(user_id,idempotency_key),
  CHECK ((free_spin_source='tokens' AND token_cost>0) OR (free_spin_source<>'tokens' AND token_cost=0))
);
CREATE INDEX IF NOT EXISTS wheel_spins_user_created_idx
  ON public.wheel_spins(user_id,created_at DESC);

CREATE TABLE IF NOT EXISTS public.user_free_spins (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE RESTRICT,
  source_type text NOT NULL CHECK (source_type IN ('referral','activity','admin','campaign','prize','registration')),
  source_id text NOT NULL,
  granted_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  expires_at timestamptz,
  consumed_at timestamptz,
  spin_id uuid UNIQUE REFERENCES public.wheel_spins(id) ON DELETE RESTRICT,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(user_id,source_type,source_id),
  CHECK ((consumed_at IS NULL AND spin_id IS NULL) OR (consumed_at IS NOT NULL AND spin_id IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS user_free_spins_available_idx
  ON public.user_free_spins(user_id,expires_at,created_at)
  WHERE consumed_at IS NULL;

CREATE TABLE IF NOT EXISTS public.wheel_daily_spin_usage (
  user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE CASCADE,
  spin_date date NOT NULL,
  used_count integer NOT NULL DEFAULT 0 CHECK (used_count >= 0),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(user_id,spin_date)
);

CREATE TABLE IF NOT EXISTS public.wheel_prize_claims (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  spin_id uuid NOT NULL UNIQUE REFERENCES public.wheel_spins(id) ON DELETE RESTRICT,
  user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE RESTRICT,
  prize_type text NOT NULL CHECK (prize_type IN ('PHYSICAL','COUPON','SUBSCRIPTION')),
  prize_name varchar(160) NOT NULL,
  prize_value bigint NOT NULL CHECK (prize_value > 0),
  inventory_id uuid REFERENCES public.wheel_prize_inventory(id) ON DELETE RESTRICT,
  status text NOT NULL DEFAULT 'pending_review'
    CHECK (status IN ('pending_review','approved','ready_for_delivery','delivered','cancelled')),
  claim_code varchar(80) UNIQUE,
  admin_note varchar(500),
  delivery_reference varchar(160),
  reviewed_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  delivered_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS wheel_prize_claims_status_created_idx
  ON public.wheel_prize_claims(status,created_at DESC);
CREATE INDEX IF NOT EXISTS wheel_prize_claims_user_created_idx
  ON public.wheel_prize_claims(user_id,created_at DESC);

INSERT INTO public.admin_permissions(code,description)
VALUES
 ('wheel.read','Read prize wheel configuration and history'),
 ('wheel.manage','Manage wheel configuration and probability versions'),
 ('prizes.manage','Manage prize inventory and claims')
ON CONFLICT(code) DO NOTHING;

INSERT INTO public.admin_role_permissions(role_id,permission_id)
SELECT r.id,p.id FROM public.admin_roles r
JOIN public.admin_permissions p ON p.code IN ('wheel.read','wheel.manage','prizes.manage')
WHERE r.code IN ('super_admin','finance_admin')
ON CONFLICT DO NOTHING;
