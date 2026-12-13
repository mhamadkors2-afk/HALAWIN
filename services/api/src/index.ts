import { attachDatabasePool } from '@neon/functions';
import { Hono } from 'hono';
import { cors } from 'hono/cors';
import { Pool } from 'pg';
import { createRemoteJWKSet, jwtVerify } from 'jose';

const app = new Hono();
const databaseUrl = process.env.DATABASE_URL;
const authBaseUrl = process.env.NEON_AUTH_BASE_URL;
const authIssuer = authBaseUrl ? new URL(authBaseUrl).origin : undefined;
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

if (pool) attachDatabasePool(pool);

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


app.get('/api/v1/public/overview', async (c) => {
  if (!pool) return c.json({ error: 'service_not_configured' }, 503);
  try {
    const [room, radio, contests, quizzes, tasks, gifts] = await Promise.all([
      pool.query(
        `SELECT code, title, description, status, admin_only_publish,
                allow_comments, allow_reactions, allow_gifts, scheduled_at
         FROM public.live_rooms WHERE code = 'main' LIMIT 1`,
      ),
      pool.query(
        `SELECT code, title, description, stream_url, is_active, sort_order
         FROM public.radio_channels WHERE is_active = true
         ORDER BY sort_order, title`,
      ),
      pool.query(
        `SELECT id, title, description, status, starts_at, ends_at
         FROM public.contests WHERE status IN ('scheduled','active')
         ORDER BY starts_at NULLS LAST LIMIT 20`,
      ),
      pool.query(
        `SELECT id, title, description, status, starts_at, ends_at, points_reward::text
         FROM public.quiz_campaigns WHERE status IN ('scheduled','active')
         ORDER BY starts_at NULLS LAST LIMIT 20`,
      ),
      pool.query(
        `SELECT code, title, description, task_type, target_value::text,
                reward_points::text, starts_at, ends_at
         FROM public.reward_tasks WHERE is_active = true
         ORDER BY created_at DESC LIMIT 30`,
      ),
      pool.query(
        `SELECT code, title, icon_key, token_cost::text
         FROM public.gift_catalog WHERE is_active = true
         ORDER BY sort_order, title`,
      ),
    ]);
    return c.json({
      room: room.rows[0] ?? null,
      radio: radio.rows,
      contests: contests.rows,
      quizzes: quizzes.rows,
      tasks: tasks.rows,
      gifts: gifts.rows,
    });
  } catch (error) {
    console.error('Public overview failed', error);
    return c.json({ error: 'overview_unavailable' }, 500);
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
    const { payload } = await jwtVerify(token, jwks, { issuer: authIssuer });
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
    const { payload } = await jwtVerify(token, jwks, { issuer: authIssuer });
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



app.get('/api/v1/economy/balances', async (c) => {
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
    const { payload } = await jwtVerify(token, jwks, { issuer: authIssuer });
    if (typeof payload.sub !== 'string') return c.json({ error: 'unauthorized' }, 401);
    userId = payload.sub;
  } catch {
    return c.json({ error: 'unauthorized' }, 401);
  }

  const client = await pool.connect();
  try {
    await client.query('BEGIN');

    const account = await client.query(
      'SELECT account_status FROM public.user_profiles WHERE user_id = $1::uuid',
      [userId],
    );
    if (account.rows[0]?.account_status === 'suspended' ||
        account.rows[0]?.account_status === 'closed') {
      await client.query('ROLLBACK');
      return c.json({ error: 'account_restricted' }, 403);
    }

    await client.query(
      `INSERT INTO public.ledger_accounts (owner_user_id, unit_code, account_kind)
       SELECT $1::uuid, code, 'user'
       FROM public.economy_units
       WHERE enabled = true
       ON CONFLICT DO NOTHING`,
      [userId],
    );

    const balances = await client.query(
      `SELECT unit_code, balance::text AS balance
       FROM public.ledger_account_balances
       WHERE owner_user_id = $1::uuid
       ORDER BY unit_code`,
      [userId],
    );

    await client.query('COMMIT');
    return c.json({
      balances: balances.rows,
      policy: {
        wallet: 'internal_non_cash',
        points: 'rewards_only',
        tokens: 'non_cash_platform_units',
        cashWithdrawals: false,
      },
    });
  } catch (error) {
    await client.query('ROLLBACK').catch(() => undefined);
    console.error('Economy balance lookup failed', error);
    return c.json({ error: 'economy_unavailable' }, 500);
  } finally {
    client.release();
  }
});

app.get('/api/v1/economy/transactions', async (c) => {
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
    const { payload } = await jwtVerify(token, jwks, { issuer: authIssuer });
    if (typeof payload.sub !== 'string') return c.json({ error: 'unauthorized' }, 401);
    userId = payload.sub;
  } catch {
    return c.json({ error: 'unauthorized' }, 401);
  }

  const requestedLimit = Number(c.req.query('limit') ?? 20);
  const limit = Number.isFinite(requestedLimit)
    ? Math.min(50, Math.max(1, Math.trunc(requestedLimit)))
    : 20;

  try {
    const result = await pool.query(
      `SELECT t.id, t.unit_code, t.transaction_type, t.source_type,
              e.side, e.amount::text AS amount, t.created_at
       FROM public.ledger_transactions t
       JOIN public.ledger_entries e ON e.transaction_id = t.id
       JOIN public.ledger_accounts a ON a.id = e.account_id
       WHERE a.owner_user_id = $1::uuid
         AND t.status IN ('posted', 'reversed')
       ORDER BY t.created_at DESC, e.id DESC
       LIMIT $2`,
      [userId, limit],
    );
    return c.json({ transactions: result.rows });
  } catch (error) {
    console.error('Economy history lookup failed', error);
    return c.json({ error: 'economy_unavailable' }, 500);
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
    const { payload } = await jwtVerify(token, jwks, { issuer: authIssuer });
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



app.get('/api/v1/admin/dashboard', async (c) => {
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
    const { payload } = await jwtVerify(token, jwks, { issuer: authIssuer });
    if (typeof payload.sub !== 'string') return c.json({ error: 'unauthorized' }, 401);
    userId = payload.sub;
  } catch {
    return c.json({ error: 'unauthorized' }, 401);
  }

  try {
    const access = await pool.query(
      `SELECT bool_or(p.code = 'dashboard.read') AS allowed
       FROM public.admin_user_roles ur
       JOIN public.admin_role_permissions rp ON rp.role_id = ur.role_id
       JOIN public.admin_permissions p ON p.id = rp.permission_id
       WHERE ur.user_id = $1::uuid`,
      [userId],
    );
    if (access.rows[0]?.allowed !== true) {
      return c.json({ error: 'permission_required' }, 403);
    }

    const [users, transactions, contests, quizzes, tasks, room, radio] = await Promise.all([
      pool.query('SELECT count(*)::text AS count FROM neon_auth."user"'),
      pool.query(`SELECT unit_code, count(*)::text AS count
                  FROM public.ledger_transactions
                  WHERE status IN ('posted','reversed') GROUP BY unit_code`),
      pool.query(`SELECT status, count(*)::text AS count FROM public.contests GROUP BY status`),
      pool.query(`SELECT status, count(*)::text AS count FROM public.quiz_campaigns GROUP BY status`),
      pool.query('SELECT count(*)::text AS count FROM public.reward_tasks WHERE is_active = true'),
      pool.query(`SELECT status FROM public.live_rooms WHERE code = 'main' LIMIT 1`),
      pool.query('SELECT count(*)::text AS count FROM public.radio_channels WHERE is_active = true'),
    ]);
    return c.json({
      users: users.rows[0]?.count ?? '0',
      transactions: transactions.rows,
      contests: contests.rows,
      quizzes: quizzes.rows,
      activeTasks: tasks.rows[0]?.count ?? '0',
      roomStatus: room.rows[0]?.status ?? 'missing',
      activeRadioChannels: radio.rows[0]?.count ?? '0',
    });
  } catch (error) {
    console.error('Admin dashboard query failed', error);
    return c.json({ error: 'dashboard_unavailable' }, 500);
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
    const { payload } = await jwtVerify(token, jwks, { issuer: authIssuer });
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

export default app;
