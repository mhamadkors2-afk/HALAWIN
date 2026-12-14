-- Allow authenticated admins to evaluate the radio-audio Storage policy
-- without exposing other administrators' role assignments.
GRANT SELECT ON TABLE
  public.admin_user_roles,
  public.admin_role_permissions,
  public.admin_permissions
TO authenticated;

DROP POLICY IF EXISTS "HALAWIN users read own admin roles"
  ON public.admin_user_roles;
CREATE POLICY "HALAWIN users read own admin roles"
  ON public.admin_user_roles
  FOR SELECT TO authenticated
  USING (user_id = (SELECT auth.uid()));

DROP POLICY IF EXISTS "HALAWIN users read permissions for own roles"
  ON public.admin_role_permissions;
CREATE POLICY "HALAWIN users read permissions for own roles"
  ON public.admin_role_permissions
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.admin_user_roles ur
      WHERE ur.role_id = admin_role_permissions.role_id
        AND ur.user_id = (SELECT auth.uid())
    )
  );

DROP POLICY IF EXISTS "HALAWIN users read own role permission catalog"
  ON public.admin_permissions;
CREATE POLICY "HALAWIN users read own role permission catalog"
  ON public.admin_permissions
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.admin_role_permissions rp
      JOIN public.admin_user_roles ur ON ur.role_id = rp.role_id
      WHERE rp.permission_id = admin_permissions.id
        AND ur.user_id = (SELECT auth.uid())
    )
  );
