-- HALAWIN migration 0016: subscription rewards and administration permission.
ALTER TABLE public.user_free_spins DROP CONSTRAINT IF EXISTS user_free_spins_source_type_check;
ALTER TABLE public.user_free_spins ADD CONSTRAINT user_free_spins_source_type_check
  CHECK(source_type=ANY(ARRAY['referral','activity','admin','campaign','prize','registration','subscription']::text[]));

INSERT INTO public.admin_permissions(code,description)
VALUES('subscriptions.manage','Create and manage subscription plans and entitlements.')
ON CONFLICT(code) DO NOTHING;

INSERT INTO public.admin_role_permissions(role_id,permission_id)
SELECT r.id,p.id FROM public.admin_roles r CROSS JOIN public.admin_permissions p
WHERE r.code IN ('super_admin','finance_admin') AND p.code='subscriptions.manage'
ON CONFLICT DO NOTHING;
