-- HALAWIN migration 0006: persistent throttling for phone authentication.
CREATE TABLE IF NOT EXISTS public.app_auth_rate_limits (
  key_hash text PRIMARY KEY,
  action_code varchar(24) NOT NULL CHECK (action_code IN ('register','login')),
  window_started_at timestamptz NOT NULL DEFAULT now(),
  attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
  blocked_until timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS app_auth_rate_limits_blocked_idx
  ON public.app_auth_rate_limits(blocked_until)
  WHERE blocked_until IS NOT NULL;
