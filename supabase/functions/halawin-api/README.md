# HALAWIN Supabase Edge API

This is the Supabase Edge Runtime deployment of the HALAWIN API.
It replaces the Neon Functions runtime while retaining the customer API routes and database authorization layer.

- Function URL: `https://etiyqwwqyvhchyvdneme.supabase.co/functions/v1/halawin-api`
- Health: `/health`
- Database health: `/health/database`
- Auth issuer/JWKS: Supabase Auth for project `etiyqwwqyvhchyvdneme`
- Database connection: Supabase-provided `SUPABASE_DB_URL` secret.
- Owner bootstrap verifies `auth.users.email_confirmed_at`; default owner email is configured in the API source and can be overridden with `HALAWIN_OWNER_EMAIL`.

The Edge Function gateway JWT check is disabled because this API validates its own customer JWTs and validates Supabase Auth JWTs for administrator endpoints. Do not remove the authentication checks in the function code.
Never place the database URL, service-role key, or other server secrets in a mobile or web client.

Customer sessions in the target database were revoked during migration because the destination signing key differs from the Neon signing key. Existing customer passwords remain hashed in `public.app_users`; users must sign in again after client cutover.
