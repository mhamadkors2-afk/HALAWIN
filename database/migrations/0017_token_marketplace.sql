-- HALAWIN migration 0017: token marketplace and fulfillment records.
CREATE TABLE IF NOT EXISTS public.market_products (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  title text NOT NULL,
  description text,
  image_url text,
  token_price bigint NOT NULL CHECK(token_price>0),
  stock_total integer,
  stock_remaining integer NOT NULL DEFAULT 0 CHECK(stock_remaining>=0),
  funding_source text NOT NULL DEFAULT 'admin' CHECK(funding_source IN ('admin','sponsor','shared')),
  sponsor_name text,
  is_active boolean NOT NULL DEFAULT false,
  created_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  updated_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK(stock_total IS NULL OR (stock_total>=0 AND stock_remaining<=stock_total)),
  CHECK(funding_source<>'sponsor' OR sponsor_name IS NOT NULL)
);
CREATE INDEX IF NOT EXISTS market_products_active_idx
  ON public.market_products(is_active,created_at DESC);

CREATE TABLE IF NOT EXISTS public.market_orders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE RESTRICT,
  product_id uuid NOT NULL REFERENCES public.market_products(id) ON DELETE RESTRICT,
  product_code_snapshot text NOT NULL,
  product_title_snapshot text NOT NULL,
  image_url_snapshot text,
  quantity integer NOT NULL CHECK(quantity BETWEEN 1 AND 100),
  token_unit_price bigint NOT NULL CHECK(token_unit_price>0),
  token_total bigint NOT NULL CHECK(token_total>0),
  status text NOT NULL DEFAULT 'pending_review'
    CHECK(status IN ('pending_review','approved','ready_for_delivery','delivered','cancelled')),
  ledger_transaction_id uuid NOT NULL REFERENCES public.ledger_transactions(id) ON DELETE RESTRICT,
  delivery_reference text,
  admin_note text,
  reviewed_by uuid REFERENCES neon_auth."user"(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  delivered_at timestamptz,
  idempotency_key text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(user_id,idempotency_key),
  CHECK((status='pending_review' AND reviewed_at IS NULL) OR (status<>'pending_review' AND reviewed_at IS NOT NULL)),
  CHECK((status='delivered' AND delivered_at IS NOT NULL AND delivery_reference IS NOT NULL) OR status<>'delivered')
);
CREATE INDEX IF NOT EXISTS market_orders_user_created_idx
  ON public.market_orders(user_id,created_at DESC);
CREATE INDEX IF NOT EXISTS market_orders_status_created_idx
  ON public.market_orders(status,created_at DESC);

INSERT INTO public.admin_permissions(code,description)
VALUES('market.manage','Manage marketplace products, orders, stock, and fulfillment.')
ON CONFLICT(code) DO NOTHING;
INSERT INTO public.admin_role_permissions(role_id,permission_id)
SELECT r.id,p.id FROM public.admin_roles r CROSS JOIN public.admin_permissions p
WHERE r.code IN ('super_admin','finance_admin') AND p.code='market.manage'
ON CONFLICT DO NOTHING;
