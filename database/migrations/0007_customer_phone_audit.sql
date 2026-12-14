-- HALAWIN migration 0007: phone verification state and customer audit attribution.
ALTER TABLE public.app_users
  ADD COLUMN IF NOT EXISTS phone_verified_at timestamptz;
ALTER TABLE public.audit_logs
  ADD COLUMN IF NOT EXISTS actor_customer_user_id uuid
    REFERENCES public.app_users(id) ON DELETE SET NULL;
CREATE INDEX IF NOT EXISTS audit_logs_customer_actor_created_idx
  ON public.audit_logs(actor_customer_user_id,created_at DESC)
  WHERE actor_customer_user_id IS NOT NULL;
