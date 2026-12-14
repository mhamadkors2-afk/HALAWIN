-- HALAWIN migration 0014: referral permissions and rejected-state invariant.
ALTER TABLE public.referrals DROP CONSTRAINT IF EXISTS referrals_check1;
ALTER TABLE public.referrals ADD CONSTRAINT referrals_resolution_timestamp_check
  CHECK (
    (status='pending' AND qualified_at IS NULL)
    OR (status='qualified' AND qualified_at IS NOT NULL)
    OR (status='rejected' AND qualified_at IS NULL)
  );

INSERT INTO public.admin_permissions(code,description)
VALUES('referrals.manage','Review referrals, configure rewards, and approve or reject referral claims.')
ON CONFLICT(code) DO NOTHING;

INSERT INTO public.admin_role_permissions(role_id,permission_id)
SELECT r.id,p.id
FROM public.admin_roles r CROSS JOIN public.admin_permissions p
WHERE r.code IN ('super_admin','finance_admin') AND p.code='referrals.manage'
ON CONFLICT DO NOTHING;
