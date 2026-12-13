import { serve } from '@hono/node-server';
import { Hono } from 'hono';
import { cors } from 'hono/cors';
import { Pool } from 'pg';
import { createRemoteJWKSet, jwtVerify } from 'jose';

const app = new Hono();
const port = Number(process.env.PORT ?? 8787);
const databaseUrl = process.env.DATABASE_URL;
const authBaseUrl = process.env.NEON_AUTH_BASE_URL;
const authJwksUrl = process.env.NEON_AUTH_JWKS_URL;
const appOrigin = process.env.APP_ORIGIN ?? 'http://localhost:5173';

const pool = databaseUrl
  ? new Pool({
      connectionString: databaseUrl,
      max: 5,
      idleTimeoutMillis: 10_000,
      connectionTimeoutMillis: 5_000,
      ssl: { rejectUnauthorized: true },
    })
  : null;

const jwks = authJwksUrl ? createRemoteJWKSet(new URL(authJwksUrl)) : null;

app.use('/api/*', cors({
  origin: appOrigin,
  allowMethods: ['GET', 'POST', 'PUT', 'DELETE', 'OPTIONS'],
  allowHeaders: ['Content-Type', 'Authorization'],
  maxAge: 600,
}));

app.get('/health', (c) => c.json({
  service: 'halawin-api',
  status: 'ok',
  databaseConfigured: Boolean(databaseUrl),
  authConfigured: Boolean(authBaseUrl && authJwksUrl),
}));

app.get('/health/database', async (c) => {
  if (!pool) return c.json({ status: 'not_configured' }, 503);
  try {
    await pool.query('select 1');
    return c.json({ status: 'ok' });
  } catch {
    return c.json({ status: 'unavailable' }, 503);
  }
});

app.get('/api/v1/me', async (c) => {
  if (!pool || !jwks || !authBaseUrl) {
    return c.json({ error: 'service_not_configured' }, 503);
  }

  const authorization = c.req.header('Authorization');
  const token = authorization?.startsWith('Bearer ')
    ? authorization.slice('Bearer '.length)
    : '';

  if (!token) return c.json({ error: 'unauthorized' }, 401);

  try {
    const { payload } = await jwtVerify(token, jwks, { issuer: authBaseUrl });
    if (typeof payload.sub !== 'string') {
      return c.json({ error: 'unauthorized' }, 401);
    }

    const result = await pool.query(
      `SELECT u.id, u.name AS auth_name, u.email,
              p.username, p.display_name, p.bio, p.avatar_object_key,
              p.locale, p.profile_visibility, p.account_status
       FROM neon_auth."user" u
       LEFT JOIN public.user_profiles p ON p.user_id = u.id
       WHERE u.id = $1::uuid
       LIMIT 1`,
      [payload.sub],
    );

    if (result.rowCount === 0) return c.json({ error: 'not_found' }, 404);
    return c.json({ user: result.rows[0] });
  } catch {
    return c.json({ error: 'unauthorized' }, 401);
  }
});

app.put('/api/v1/me/profile', async (c) => {
  if (!pool || !jwks || !authBaseUrl) {
    return c.json({ error: 'service_not_configured' }, 503);
  }

  const authorization = c.req.header('Authorization');
  const token = authorization?.startsWith('Bearer ')
    ? authorization.slice('Bearer '.length)
    : '';

  if (!token) return c.json({ error: 'unauthorized' }, 401);

  let userId: string;
  try {
    const { payload } = await jwtVerify(token, jwks, { issuer: authBaseUrl });
    if (typeof payload.sub !== 'string') return c.json({ error: 'unauthorized' }, 401);
    userId = payload.sub;
  } catch {
    return c.json({ error: 'unauthorized' }, 401);
  }

  const body = await c.req.json().catch(() => null) as
    | { username?: unknown; displayName?: unknown; bio?: unknown; locale?: unknown }
    | null;

  if (!body ||
      typeof body.username !== 'string' ||
      !/^[a-zA-Z0-9_]{3,24}$/.test(body.username) ||
      typeof body.displayName !== 'string' ||
      body.displayName.trim().length < 1 ||
      body.displayName.trim().length > 60 ||
      (body.bio !== undefined && body.bio !== null &&
        (typeof body.bio !== 'string' || body.bio.length > 280)) ||
      (body.locale !== undefined &&
        (typeof body.locale !== 'string' || !/^[a-z]{2}(-[A-Z]{2})?$/.test(body.locale)))) {
    return c.json({ error: 'validation_error' }, 400);
  }

  try {
    const result = await pool.query(
      `INSERT INTO public.user_profiles
         (user_id, username, display_name, bio, locale)
       VALUES ($1::uuid, $2, $3, $4, $5)
       ON CONFLICT (user_id) DO UPDATE SET
         username = EXCLUDED.username,
         display_name = EXCLUDED.display_name,
         bio = EXCLUDED.bio,
         locale = EXCLUDED.locale,
         updated_at = now()
       RETURNING user_id, username, display_name, bio, locale,
                 profile_visibility, account_status, updated_at`,
      [
        userId,
        body.username,
        body.displayName.trim(),
        typeof body.bio === 'string' ? body.bio : null,
        typeof body.locale === 'string' ? body.locale : 'ar',
      ],
    );
    return c.json({ profile: result.rows[0] });
  } catch (error) {
    const message = error instanceof Error ? error.message.toLowerCase() : '';
    if (message.includes('unique')) return c.json({ error: 'username_taken' }, 409);
    console.error('Profile update failed', error);
    return c.json({ error: 'profile_update_failed' }, 500);
  }
});


app.get('/api/v1/admin/me', async (c) => {
  if (!pool || !jwks || !authBaseUrl) {
    return c.json({ error: 'service_not_configured' }, 503);
  }

  const authorization = c.req.header('Authorization');
  const token = authorization?.startsWith('Bearer ')
    ? authorization.slice('Bearer '.length)
    : '';

  if (!token) return c.json({ error: 'unauthorized' }, 401);

  try {
    const { payload } = await jwtVerify(token, jwks, { issuer: authBaseUrl });
    if (typeof payload.sub !== 'string') return c.json({ error: 'unauthorized' }, 401);

    const result = await pool.query(
      `SELECT r.code, r.name,
              COALESCE(array_agg(DISTINCT p.code)
                FILTER (WHERE p.code IS NOT NULL), ARRAY[]::text[]) AS permissions
       FROM public.admin_user_roles ur
       JOIN public.admin_roles r ON r.id = ur.role_id
       LEFT JOIN public.admin_role_permissions rp ON rp.role_id = r.id
       LEFT JOIN public.admin_permissions p ON p.id = rp.permission_id
       WHERE ur.user_id = $1::uuid
       GROUP BY r.id, r.code, r.name
       ORDER BY r.code`,
      [payload.sub],
    );

    if (result.rowCount === 0) return c.json({ error: 'admin_access_required' }, 403);
    return c.json({ admin: { userId: payload.sub, roles: result.rows } });
  } catch {
    return c.json({ error: 'unauthorized' }, 401);
  }
});


app.post('/api/v1/admin/bootstrap/claim-first-owner', async (c) => {
  if (!pool || !jwks || !authBaseUrl) {
    return c.json({ error: 'service_not_configured' }, 503);
  }

  const ownerEmail = process.env.HALAWIN_OWNER_EMAIL?.trim().toLowerCase();
  if (!ownerEmail) return c.json({ error: 'bootstrap_disabled' }, 404);

  const authorization = c.req.header('Authorization');
  const token = authorization?.startsWith('Bearer ')
    ? authorization.slice('Bearer '.length)
    : '';
  if (!token) return c.json({ error: 'unauthorized' }, 401);

  let userId: string;
  try {
    const { payload } = await jwtVerify(token, jwks, { issuer: authBaseUrl });
    if (typeof payload.sub !== 'string') return c.json({ error: 'unauthorized' }, 401);
    userId = payload.sub;
  } catch {
    return c.json({ error: 'unauthorized' }, 401);
  }

  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    await client.query("SELECT pg_advisory_xact_lock(hashtext('halawin:first-owner-bootstrap'))");

    const account = await client.query(
      'SELECT email, "emailVerified" FROM neon_auth."user" WHERE id = $1::uuid FOR UPDATE',
      [userId],
    );

    if (account.rowCount !== 1 ||
        String(account.rows[0].email).toLowerCase() !== ownerEmail ||
        account.rows[0].emailVerified !== true) {
      await client.query('ROLLBACK');
      return c.json({ error: 'owner_identity_not_verified' }, 403);
    }

    const existing = await client.query(
      `SELECT 1
       FROM public.admin_user_roles ur
       JOIN public.admin_roles r ON r.id = ur.role_id
       WHERE r.code = 'super_admin'
       LIMIT 1`,
    );

    if ((existing.rowCount ?? 0) > 0) {
      await client.query('ROLLBACK');
      return c.json({ error: 'first_owner_already_claimed' }, 409);
    }

    await client.query(
      `INSERT INTO public.admin_user_roles (user_id, role_id)
       SELECT $1::uuid, id FROM public.admin_roles
       WHERE code = 'super_admin'
       ON CONFLICT DO NOTHING`,
      [userId],
    );
    await client.query(
      `INSERT INTO public.audit_logs (actor_user_id, action_code, target_type, target_id)
       VALUES ($1::uuid, 'admin.bootstrap_first_owner', 'user', $1)`,
      [userId],
    );

    await client.query('COMMIT');
    return c.json({ success: true, role: 'super_admin' });
  } catch (error) {
    await client.query('ROLLBACK').catch(() => undefined);
    console.error('First owner bootstrap failed', error);
    return c.json({ error: 'bootstrap_failed' }, 500);
  } finally {
    client.release();
  }
});

app.notFound((c) => c.json({ error: 'not_found' }, 404));
app.onError((error, c) => {
  console.error('HALAWIN API error', error);
  return c.json({ error: 'internal_error' }, 500);
});

serve({ fetch: app.fetch, port }, (info) => {
  console.log(`HALAWIN API listening on port ${info.port}`);
});
