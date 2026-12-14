import { Hono } from 'npm:hono@4.6.16';
import { cors } from 'npm:hono@4.6.16/cors';
import pg from 'npm:pg@8.13.1';
const { Pool } = pg;
import { createRemoteJWKSet, jwtVerify } from 'npm:jose@6.0.8';
import { createCustomerRoutes, verifyCustomer } from './customer_auth.ts';

const app = new Hono().basePath('/halawin-api');
const databaseUrl = Deno.env.get('SUPABASE_DB_URL');
const authBaseUrl = Deno.env.get('SUPABASE_AUTH_URL') ?? `${Deno.env.get('SUPABASE_URL')}/auth/v1`;
const authIssuer = authBaseUrl;
const authJwksUrl = Deno.env.get('SUPABASE_JWKS_URL') ?? `${authBaseUrl}/.well-known/jwks.json`;
const appOrigin = Deno.env.get('APP_ORIGIN') ?? '*';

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

app.route('/', createCustomerRoutes(pool, jwks, authIssuer));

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
    const radioSetting = await pool.query(`SELECT enabled FROM public.feature_flags WHERE key='radio.enabled' LIMIT 1`);
    const radioEnabled = radioSetting.rows[0]?.enabled !== false;
    const [room, radio, radioPrograms, contests, quizzes, tasks, gifts] = await Promise.all([
      pool.query(
        `SELECT code, title, description, status, admin_only_publish, stream_url,
                allow_comments, allow_reactions, allow_gifts, scheduled_at
         FROM public.live_rooms WHERE code = 'main' LIMIT 1`,
      ),
      pool.query(
        `SELECT id,code,title,description,stream_url,is_active,sort_order
         FROM public.radio_channels ch
         WHERE $1::boolean AND is_active=true AND (stream_url IS NOT NULL OR EXISTS (
           SELECT 1 FROM public.radio_tracks t WHERE t.channel_id=ch.id AND t.is_active=true
         ))
         ORDER BY sort_order,title`,
        [radioEnabled],
      ),
      pool.query(
        `SELECT p.id,p.title,p.host_name,p.description,p.starts_at,p.ends_at,ch.title AS channel_title
         FROM public.radio_programs p
         JOIN public.radio_channels ch ON ch.id=p.channel_id
         WHERE $1::boolean AND p.is_published=true AND ch.is_active=true
           AND p.ends_at > now() - interval '6 hours'
         ORDER BY p.starts_at LIMIT 50`,
        [radioEnabled],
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
    const radioTracks = await pool.query(
      `SELECT t.id,t.channel_id,ch.code AS channel_code,t.title,t.mime_type,t.duration_seconds,t.sort_order,
              t.created_at,
              concat(rtrim($1::text,'/'),'/storage/v1/object/public/radio-audio/',
                (SELECT string_agg(encode(convert_to(part,'UTF8'),'escape'),'/' ORDER BY ord)
                 FROM unnest(string_to_array(t.object_key,'/')) WITH ORDINALITY AS p(part,ord))) AS public_url
       FROM public.radio_tracks t
       JOIN public.radio_channels ch ON ch.id=t.channel_id
       WHERE $2::boolean AND t.is_active=true AND ch.is_active=true
       ORDER BY ch.sort_order,t.sort_order,t.created_at,t.id`,
      [Deno.env.get('SUPABASE_URL') ?? '', radioEnabled],
    );
    return c.json({
      room: room.rows[0] ?? null,
      radioEnabled,
      radio: radio.rows,
      radioTracks: radioTracks.rows,
      radioPrograms: radioPrograms.rows,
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
  if (!pool) return c.json({ error: 'service_not_configured' }, 503);
  const userId = await verifyCustomer(c, pool);
  if (!userId) return c.json({ error: 'unauthorized' }, 401);
  const result = await pool.query(
    `SELECT u.id,u.phone_e164,u.profile_completed,u.status,
            p.username,p.display_name,p.public_id,p.first_name,p.middle_name,p.last_name,
            p.birth_date,p.gender,p.bio,p.avatar_object_key,p.locale,p.profile_visibility,
            sub.plan_code_snapshot AS membership_code,sub.plan_title_snapshot AS membership_title,
            sub.badge_key_snapshot AS membership_badge_key,sub.badge_color_snapshot AS membership_badge_color,
            sub.comment_style_snapshot AS membership_comment_style,
            sub.profile_frame_key_snapshot AS membership_profile_frame_key,
            sub.comment_frame_key_snapshot AS membership_comment_frame_key,
            sub.discount_percent_snapshot AS membership_discount_percent,sub.ends_at AS membership_ends_at
     FROM public.app_users u LEFT JOIN public.user_profiles p ON p.user_id=u.id
     LEFT JOIN LATERAL (
       SELECT s.plan_code_snapshot,s.plan_title_snapshot,s.badge_key_snapshot,s.badge_color_snapshot,
              s.comment_style_snapshot,s.profile_frame_key_snapshot,s.comment_frame_key_snapshot,s.discount_percent_snapshot,s.ends_at
       FROM public.user_subscriptions s
       WHERE s.user_id=u.id AND s.status='active' AND s.ends_at>now()
       ORDER BY s.ends_at DESC LIMIT 1
     ) sub ON true
     WHERE u.id=$1::uuid LIMIT 1`,
    [userId],
  );
  if (result.rowCount !== 1) return c.json({ error: 'not_found' }, 404);
  return c.json({ user: result.rows[0] });
});

app.put('/api/v1/me/profile', async (c) => {
  if (!pool) return c.json({ error: 'service_not_configured' }, 503);
  const userId = await verifyCustomer(c, pool);
  if (!userId) return c.json({ error: 'unauthorized' }, 401);

  const body = await c.req.json().catch(() => null) as
    | { username?: unknown; displayName?: unknown; bio?: unknown; locale?: unknown }
    | null;

  if (!body ||
      (body.username !== undefined && (typeof body.username !== 'string' || !/^[a-zA-Z0-9_]{3,24}$/.test(body.username))) ||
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
    const existing = await pool.query('SELECT username FROM public.user_profiles WHERE user_id=$1::uuid',[userId]);
    const username = typeof body.username === 'string' ? body.username : (existing.rows[0]?.username ?? `u${userId.replace(/-/g,'').slice(0,12)}`);
    const result = await pool.query(
      `INSERT INTO public.user_profiles
         (user_id, username, display_name, bio, locale)
       VALUES ($1::uuid, $2, $3, $4, $5)
       ON CONFLICT (user_id) DO UPDATE SET
         username = EXCLUDED.username,
         display_name = EXCLUDED.display_name,
         bio = COALESCE(EXCLUDED.bio,user_profiles.bio),
         locale = EXCLUDED.locale,
         updated_at = now()
       RETURNING user_id, username, display_name, public_id, bio, locale,
                 profile_visibility, account_status, updated_at`,
      [
        userId,
        username,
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
  if (!pool) return c.json({ error: 'service_not_configured' }, 503);
  const userId = await verifyCustomer(c, pool);
  if (!userId) return c.json({ error: 'unauthorized' }, 401);

  const client = await pool.connect();
  try {
    await client.query('BEGIN');

    const account = await client.query(
      'SELECT status,profile_completed FROM public.app_users WHERE id = $1::uuid',
      [userId],
    );
    if (account.rows[0]?.status !== 'active' || !account.rows[0]?.profile_completed) {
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
        wallet: 'internal_non_withdrawable_convertible_to_tokens',
        points: 'rewards_only',
        tokens: 'non_cash_platform_units_with_manual_sham_cash_topups',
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
  if (!pool) return c.json({ error: 'service_not_configured' }, 503);
  const userId = await verifyCustomer(c, pool);
  if (!userId) return c.json({ error: 'unauthorized' }, 401);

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
      pool.query('SELECT count(*)::text AS count FROM public.app_users'),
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

  const ownerEmail = (Deno.env.get('HALAWIN_OWNER_EMAIL') ?? 'mhamadkors2@gmail.com').trim().toLowerCase();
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
      'SELECT email, (email_confirmed_at IS NOT NULL) AS email_verified FROM auth.users WHERE id = $1::uuid FOR UPDATE',
      [userId],
    );

    if (account.rowCount !== 1 ||
        String(account.rows[0].email).toLowerCase() !== ownerEmail ||
        account.rows[0].email_verified !== true) {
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

Deno.serve(app.fetch);
