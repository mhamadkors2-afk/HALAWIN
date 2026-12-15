import { Buffer } from 'node:buffer';
import { createHmac, randomBytes, randomUUID, randomInt, scrypt as scryptCallback, timingSafeEqual } from 'node:crypto';
import { Hono, type Context } from 'npm:hono@4.6.16';
import { SignJWT, jwtVerify, type JWTPayload, type JWTVerifyGetKey } from 'npm:jose@6.0.8';
import type { Pool } from 'npm:pg@8.13.1';

const ISSUER = 'halawin-customer-auth';
const AUDIENCE = 'halawin-mobile';
const LIVE_ROOM_TOPIC = 'halawin:live:main';

async function broadcastLiveRoomEvent(
  _pool: Pool,
  event: string,
  payload: Record<string, unknown>,
): Promise<void> {
  const projectUrl = Deno.env.get('SUPABASE_URL');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!projectUrl || !serviceKey) throw new Error('realtime_broadcast_not_configured');
  const response = await fetch(`${projectUrl}/realtime/v1/api/broadcast`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'apikey': serviceKey,
      'Authorization': `Bearer ${serviceKey}`,
    },
    body: JSON.stringify({
      messages: [{ topic: LIVE_ROOM_TOPIC, event, payload, private: true }],
    }),
  });
  if (!response.ok) {
    const detail = await response.text().catch(() => '');
    throw new Error(`realtime_broadcast_failed_${response.status}:${detail.slice(0,200)}`);
  }
}

let signingKeyCache: Uint8Array | null = null;

async function signingKey(pool: Pool): Promise<Uint8Array> {
  if (signingKeyCache) return signingKeyCache;
  const result = await pool.query('SELECT secret FROM private_auth.signing_keys WHERE id=1');
  if (result.rowCount !== 1) throw new Error('customer_signing_key_missing');
  signingKeyCache = new Uint8Array(result.rows[0].secret as Buffer);
  return signingKeyCache;
}

export function normalizeSyrianPhone(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  let phone = value.trim().replace(/[\s().-]/g, '');
  if (phone.startsWith('00963')) phone = `+${phone.slice(2)}`;
  else if (phone.startsWith('963')) phone = `+${phone}`;
  else if (phone.startsWith('09')) phone = `+963${phone.slice(1)}`;
  else if (/^9\d{8}$/.test(phone)) phone = `+963${phone}`;
  return /^\+9639\d{8}$/.test(phone) ? phone : null;
}

function hashPassword(password: string, salt: Buffer): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    scryptCallback(password, salt, 64, {
      N: 16384, r: 8, p: 1, maxmem: 64 * 1024 * 1024,
    }, (error, key) => error ? reject(error) : resolve(key as Buffer));
  });
}

async function makePassword(password: string) {
  const salt = randomBytes(16);
  const hash = await hashPassword(password, salt);
  return { salt: salt.toString('hex'), hash: hash.toString('hex') };
}

async function checkPassword(password: string, saltHex: string, hashHex: string) {
  try {
    const expected = Buffer.from(hashHex, 'hex');
    const actual = await hashPassword(password, Buffer.from(saltHex, 'hex'));
    return expected.length === actual.length && timingSafeEqual(expected, actual);
  } catch {
    return false;
  }
}

async function rateAllowed(pool: Pool, phone: string, action: 'register' | 'login') {
  const key = await signingKey(pool);
  const keyHash = createHmac('sha256', Buffer.from(key)).update(`${action}:${phone}`).digest('hex');
  const result = await pool.query(
    `INSERT INTO public.app_auth_rate_limits(key_hash,action_code,window_started_at,attempt_count)
     VALUES($1,$2,now(),1)
     ON CONFLICT(key_hash) DO UPDATE SET
       action_code=EXCLUDED.action_code,
       window_started_at=CASE WHEN app_auth_rate_limits.window_started_at < now()-interval '15 minutes'
         THEN now() ELSE app_auth_rate_limits.window_started_at END,
       attempt_count=CASE WHEN app_auth_rate_limits.window_started_at < now()-interval '15 minutes'
         THEN 1 ELSE app_auth_rate_limits.attempt_count+1 END,
       blocked_until=CASE WHEN app_auth_rate_limits.window_started_at < now()-interval '15 minutes'
         THEN NULL WHEN app_auth_rate_limits.attempt_count+1 > 10
         THEN now()+interval '15 minutes' ELSE app_auth_rate_limits.blocked_until END,
       updated_at=now()
     RETURNING blocked_until`,
    [keyHash, action],
  );
  return !result.rows[0]?.blocked_until || new Date(result.rows[0].blocked_until).getTime() <= Date.now();
}

async function issueSession(pool: Pool, userId: string) {
  const jti = randomUUID();
  const expiresAt = new Date(Date.now() + 30 * 24 * 60 * 60 * 1000);
  const token = await new SignJWT({ scope: 'customer' })
    .setProtectedHeader({ alg: 'HS256', typ: 'JWT' })
    .setIssuer(ISSUER).setAudience(AUDIENCE).setSubject(userId)
    .setJti(jti).setIssuedAt().setExpirationTime('30d')
    .sign(await signingKey(pool));
  await pool.query(
    'INSERT INTO public.app_user_sessions(user_id,jti,expires_at) VALUES($1::uuid,$2::uuid,$3)',
    [userId, jti, expiresAt],
  );
  return { token, expiresAt: expiresAt.toISOString() };
}

export async function verifyCustomer(c: Context, pool: Pool | null): Promise<string | null> {
  if (!pool) return null;
  const header = c.req.header('Authorization') ?? '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (!token) return null;
  try {
    const { payload } = await jwtVerify(token, await signingKey(pool), {
      issuer: ISSUER, audience: AUDIENCE,
    });
    if (!payload.sub || !payload.jti) return null;
    const session = await pool.query(
      `SELECT 1 FROM public.app_user_sessions s
       JOIN public.app_users u ON u.id=s.user_id
       WHERE s.jti=$1::uuid AND s.user_id=$2::uuid
         AND s.revoked_at IS NULL AND s.expires_at>now() AND u.status='active'`,
      [payload.jti, payload.sub],
    );
    return session.rowCount === 1 ? payload.sub : null;
  } catch {
    return null;
  }
}

function positiveInt(value: unknown): bigint | null {
  try {
    if (typeof value !== 'string' && typeof value !== 'number') return null;
    if (typeof value === 'number' && (!Number.isSafeInteger(value) || value <= 0)) return null;
    const n = BigInt(value);
    return n > 0n && n <= 9007199254740991n ? n : null;
  } catch { return null; }
}

async function adminId(c: Context, jwks: JWTVerifyGetKey | null, issuer?: string) {
  const header = c.req.header('Authorization') ?? '';
  const token = header.startsWith('Bearer ') ? header.slice(7) : '';
  if (!token || !jwks) return null;
  try {
    const options = issuer ? { issuer } : {};
    const { payload } = await jwtVerify(token, jwks, options);
    return typeof payload.sub === 'string' ? payload.sub : null;
  } catch { return null; }
}

async function can(pool: Pool, userId: string, permission: string) {
  const result = await pool.query(
    `SELECT 1 FROM public.admin_user_roles ur
     JOIN public.admin_roles r ON r.id=ur.role_id
     LEFT JOIN public.admin_role_permissions rp ON rp.role_id=r.id
     LEFT JOIN public.admin_permissions p ON p.id=rp.permission_id
     WHERE ur.user_id=$1::uuid AND (r.code='super_admin' OR p.code=$2) LIMIT 1`,
    [userId, permission],
  );
  return result.rowCount === 1;
}


function cloudflareRealtimeCredentials() {
  const appId = Deno.env.get('CLOUDFLARE_REALTIME_APP_ID');
  const appSecret = Deno.env.get('CLOUDFLARE_REALTIME_APP_SECRET');
  if (!appId || !appSecret) throw new Error('cloudflare_sfu_not_configured');
  return { appId, appSecret };
}

async function cloudflareRealtimeRequest(
  appId: string,
  appSecret: string,
  path: string,
  method: 'GET' | 'POST' | 'PUT',
  body?: Record<string, unknown>,
): Promise<Record<string, any>> {
  const response = await fetch(`https://rtc.live.cloudflare.com/v1/apps/${encodeURIComponent(appId)}${path}`, {
    method,
    headers: {
      'Authorization': `Bearer ${appSecret}`,
      'Content-Type': 'application/json',
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
  const payload = await response.json().catch(() => null);
  if (!response.ok || !payload || typeof payload !== 'object') {
    console.error('Cloudflare Realtime request failed', {
      path,
      status: response.status,
      errors: Array.isArray(payload?.errors) ? payload.errors.slice(0, 3) : undefined,
    });
    throw new Error('cloudflare_sfu_request_failed');
  }
  return payload as Record<string, any>;
}

async function cloudflareTurnIceServers(customIdentifier: string): Promise<{ iceServers: unknown[]; turnEnabled: boolean }> {
  const keyId = Deno.env.get('CLOUDFLARE_REALTIME_TURN_KEY_ID');
  const keySecret = Deno.env.get('CLOUDFLARE_REALTIME_TURN_KEY_SECRET');
  const fallback = [{ urls: 'stun:stun.cloudflare.com:3478' }];
  if (!keyId || !keySecret) return { iceServers: fallback, turnEnabled: false };
  try {
    const response = await fetch(
      `https://rtc.live.cloudflare.com/v1/turn/keys/${encodeURIComponent(keyId)}/credentials/generate-ice-servers`,
      {
        method: 'POST',
        headers: {
          'Authorization': `Bearer ${keySecret}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({ ttl: 7200, customIdentifier: customIdentifier.replace(/[^A-Za-z0-9_-]/g, '').slice(0, 32) }),
      },
    );
    const payload = await response.json().catch(() => null);
    if (!response.ok || !Array.isArray(payload?.iceServers) || payload.iceServers.length === 0) {
      console.error('Cloudflare TURN credential generation failed', { status: response.status });
      return { iceServers: fallback, turnEnabled: false };
    }
    return { iceServers: payload.iceServers, turnEnabled: true };
  } catch (error) {
    console.error('Cloudflare TURN credential generation failed', error);
    return { iceServers: fallback, turnEnabled: false };
  }
}

async function closeCloudflarePublisher(
  appId: string,
  appSecret: string,
  sessionId: string,
  mid: string,
): Promise<void> {
  await cloudflareRealtimeRequest(appId, appSecret,
    `/sessions/${encodeURIComponent(sessionId)}/tracks/close`, 'PUT', {
      tracks: [{ mid }],
      force: true,
    });
}

export function createCustomerRoutes(pool: Pool | null, jwks: JWTVerifyGetKey | null, issuer?: string) {
  const routes = new Hono();

  routes.post('/api/v1/auth/register', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const body = await c.req.json().catch(() => null) as { phone?: unknown; password?: unknown; referralCode?: unknown } | null;
    const phone = normalizeSyrianPhone(body?.phone);
    const password = body?.password;
    const referralCode = typeof body?.referralCode === 'string' ? body.referralCode.trim().toUpperCase() : '';
    if (!phone || typeof password !== 'string' || password.length < 10 || password.length > 128) {
      return c.json({ error: 'validation_error', message: 'أدخل رقم هاتف سوري صحيحاً وكلمة مرور من 10 أحرف على الأقل.' }, 400);
    }
    let referrerId: string | null = null;
    if (referralCode) {
      if (!/^[A-Z0-9]{6,16}$/.test(referralCode)) return c.json({error:'invalid_referral_code'},400);
      const referrer = await pool.query(
        "SELECT id FROM public.app_users WHERE referral_code=$1 AND status='active' LIMIT 1",
        [referralCode],
      );
      if (referrer.rowCount !== 1) return c.json({error:'invalid_referral_code'},404);
      referrerId = referrer.rows[0].id as string;
    }
    if (!await rateAllowed(pool, phone, 'register')) return c.json({ error: 'rate_limited' }, 429);
    const credentials = await makePassword(password);
    const client = await pool.connect();
    let createdUser: {id:string; referral_code:string} | null = null;
    try {
      await client.query('BEGIN');
      const result = await client.query(
        'INSERT INTO public.app_users(phone_e164,password_salt,password_hash,referred_by_user_id) VALUES($1,$2,$3,$4::uuid) RETURNING id,referral_code',
        [phone, credentials.salt, credentials.hash, referrerId],
      );
      createdUser = {id:result.rows[0].id as string,referral_code:result.rows[0].referral_code as string};
      if (referrerId) {
        await client.query(
          `INSERT INTO public.referrals(referrer_user_id,referred_user_id,referral_code)
           VALUES($1::uuid,$2::uuid,$3)`,
          [referrerId,createdUser.id,referralCode],
        );
      }
      await client.query(
        `INSERT INTO public.audit_logs(actor_customer_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'customer.registered','app_user',$1,$2::jsonb)`,
        [createdUser.id,JSON.stringify({phone,referrerId,referralCode:createdUser.referral_code})],
      );
      await client.query('COMMIT');
    } catch (error) {
      await client.query('ROLLBACK').catch(() => undefined);
      if ((error as { code?: string })?.code === '23505') {
        return c.json({ error: 'phone_already_registered' }, 409);
      }
      console.error('Phone registration failed', error);
      return c.json({ error: 'registration_failed' }, 500);
    } finally {
      client.release();
    }
    if (!createdUser) return c.json({error:'registration_failed'},500);
    try {
      const session = await issueSession(pool, createdUser.id);
      return c.json({ token: session.token, expiresAt: session.expiresAt,
        user: { id: createdUser.id, phone, referralCode: createdUser.referral_code, profileCompleted: false } }, 201);
    } catch (error) {
      console.error('Customer session creation failed after registration', error);
      return c.json({ error: 'registration_session_failed' }, 500);
    }
  });

  routes.post('/api/v1/auth/login', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const body = await c.req.json().catch(() => null) as { phone?: unknown; password?: unknown } | null;
    const phone = normalizeSyrianPhone(body?.phone);
    const password = body?.password;
    if (!phone || typeof password !== 'string' || password.length < 1 || password.length > 128) {
      return c.json({ error: 'invalid_credentials' }, 401);
    }
    if (!await rateAllowed(pool, phone, 'login')) return c.json({ error: 'rate_limited' }, 429);
    try {
      const result = await pool.query(
        'SELECT id,password_salt,password_hash,profile_completed FROM public.app_users WHERE phone_e164=$1 AND status=\'active\' LIMIT 1',
        [phone],
      );
      const user = result.rows[0];
      if (!user || !await checkPassword(password, user.password_salt, user.password_hash)) {
        return c.json({ error: 'invalid_credentials' }, 401);
      }
      const session = await issueSession(pool, user.id);
      return c.json({ token: session.token, expiresAt: session.expiresAt,
        user: { id: user.id, phone, profileCompleted: user.profile_completed } });
    } catch (error) {
      console.error('Phone login failed', error);
      return c.json({ error: 'login_unavailable' }, 500);
    }
  });

  routes.get('/api/v1/auth/session', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId = await verifyCustomer(c, pool);
    if (!userId) return c.json({ error: 'unauthorized' }, 401);
    const result = await pool.query(
      `SELECT u.id,u.phone_e164,u.profile_completed,u.status,
              p.first_name,p.middle_name,p.last_name,p.birth_date,p.gender,p.display_name,p.public_id,p.username,
              sub.plan_code_snapshot AS membership_code,sub.plan_title_snapshot AS membership_title,
              sub.badge_key_snapshot AS membership_badge_key,sub.badge_color_snapshot AS membership_badge_color,
              sub.comment_style_snapshot AS membership_comment_style,sub.discount_percent_snapshot AS membership_discount_percent,
              sub.ends_at AS membership_ends_at
       FROM public.app_users u LEFT JOIN public.user_profiles p ON p.user_id=u.id
       LEFT JOIN LATERAL (
         SELECT s.plan_code_snapshot,s.plan_title_snapshot,s.badge_key_snapshot,s.badge_color_snapshot,
                s.comment_style_snapshot,s.discount_percent_snapshot,s.ends_at
         FROM public.user_subscriptions s
         WHERE s.user_id=u.id AND s.status='active' AND s.ends_at>now()
         ORDER BY s.ends_at DESC LIMIT 1
       ) sub ON true
       WHERE u.id=$1::uuid`, [userId],
    );
    return result.rowCount === 1 ? c.json({ user: result.rows[0] }) : c.json({ error: 'not_found' }, 404);
  });

  routes.post('/api/v1/auth/logout', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const header = c.req.header('Authorization') ?? '';
    const token = header.startsWith('Bearer ') ? header.slice(7) : '';
    if (token) {
      try {
        const { payload } = await jwtVerify(token, await signingKey(pool), { issuer: ISSUER, audience: AUDIENCE });
        if (payload.jti) await pool.query(
          'UPDATE public.app_user_sessions SET revoked_at=now() WHERE jti=$1::uuid AND revoked_at IS NULL',
          [payload.jti],
        );
      } catch { /* an invalid or expired session is already signed out */ }
    }
    return c.json({ success: true });
  });

  routes.post('/api/v1/me/onboarding', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId = await verifyCustomer(c, pool);
    if (!userId) return c.json({ error: 'unauthorized' }, 401);
    const body = await c.req.json().catch(() => null) as {
      firstName?: unknown; middleName?: unknown; lastName?: unknown; birthDate?: unknown; gender?: unknown;
    } | null;
    const first = typeof body?.firstName === 'string' ? body.firstName.trim() : '';
    const middle = typeof body?.middleName === 'string' ? body.middleName.trim() : '';
    const last = typeof body?.lastName === 'string' ? body.lastName.trim() : '';
    const birth = typeof body?.birthDate === 'string' ? body.birthDate : '';
    const gender = body?.gender;
    const date = /^\d{4}-\d{2}-\d{2}$/.test(birth) ? new Date(`${birth}T00:00:00Z`) : null;
    if (!first || !middle || !last || first.length > 80 || middle.length > 80 || last.length > 80 ||
        !date || Number.isNaN(date.getTime()) || date.toISOString().slice(0,10) !== birth ||
        date.getTime() > Date.now() || !['male','female'].includes(String(gender))) {
      return c.json({ error: 'validation_error' }, 400);
    }
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const account = await client.query('SELECT profile_completed FROM public.app_users WHERE id=$1::uuid FOR UPDATE', [userId]);
      if (account.rowCount !== 1) { await client.query('ROLLBACK'); return c.json({ error: 'not_found' }, 404); }
      if (account.rows[0].profile_completed) { await client.query('ROLLBACK'); return c.json({ error: 'profile_already_completed' }, 409); }
      const username = `u${userId.replace(/-/g,'').slice(0,12)}`;
      const displayName = [first,middle,last].join(' ');
      await client.query(
        `INSERT INTO public.user_profiles(user_id,username,display_name,first_name,middle_name,last_name,birth_date,gender)
         VALUES($1::uuid,$2,$3,$4,$5,$6,$7::date,$8)`,
        [userId,username,displayName,first,middle,last,birth,gender],
      );
      await client.query('UPDATE public.app_users SET profile_completed=true,updated_at=now() WHERE id=$1::uuid',[userId]);
      await client.query('COMMIT');
      const profile=await pool.query('SELECT public_id,username,display_name FROM public.user_profiles WHERE user_id=$1::uuid',[userId]);
      return c.json({ success: true, profile: { ...profile.rows[0], displayName, birthDate: birth, gender } });
    } catch (error) {
      await client.query('ROLLBACK').catch(() => undefined);
      console.error('Onboarding failed', error);
      return c.json({ error: 'onboarding_failed' }, 500);
    } finally { client.release(); }
  });

  routes.put('/api/v1/me/profile',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    const body=await c.req.json().catch(()=>null) as any;
    const displayName=typeof body?.displayName==='string'?body.displayName.trim().replace(/\s+/g,' '):'';
    if(displayName.length<2||displayName.length>40||/[<>\u0000-\u001f]/.test(displayName)){
      return c.json({error:'invalid_display_name'},400);
    }
    const result=await pool.query(
      `UPDATE public.user_profiles SET display_name=$2,updated_at=now()
       WHERE user_id=$1::uuid RETURNING public_id,username,display_name`,
      [userId,displayName],
    );
    if(!result.rowCount)return c.json({error:'profile_not_found'},404);
    return c.json({profile:result.rows[0]});
  });

  routes.get('/api/v1/notifications', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId = await verifyCustomer(c, pool);
    if (!userId) return c.json({ error: 'unauthorized' }, 401);
    const afterRaw = c.req.query('afterId');
    const afterId = afterRaw === undefined ? 0 : Number(afterRaw);
    if (!Number.isSafeInteger(afterId) || afterId < 0) return c.json({ error: 'validation_error' }, 400);
    const [rows, unread] = await Promise.all([
      pool.query(`SELECT id,notification_type,title,body,payload,read_at,created_at
        FROM public.user_notifications WHERE user_id=$1::uuid AND id>$2 ORDER BY id DESC LIMIT 30`, [userId, afterId]),
      pool.query('SELECT count(*)::int AS count FROM public.user_notifications WHERE user_id=$1::uuid AND read_at IS NULL', [userId]),
    ]);
    return c.json({ notifications: rows.rows.reverse(), unreadCount: Number(unread.rows[0]?.count ?? 0) });
  });

  routes.post('/api/v1/notifications/:id/read', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId = await verifyCustomer(c, pool);
    if (!userId) return c.json({ error: 'unauthorized' }, 401);
    const id = Number(c.req.param('id'));
    if (!Number.isSafeInteger(id) || id <= 0) return c.json({ error: 'validation_error' }, 400);
    await pool.query('UPDATE public.user_notifications SET read_at=COALESCE(read_at,now()) WHERE id=$1 AND user_id=$2::uuid', [id, userId]);
    return c.json({ success: true });
  });

  routes.get('/api/v1/subscriptions',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    const [plans,current]=await Promise.all([
      pool.query(
        `SELECT id,code,title,description,duration_days,token_price::text,free_spins,benefits,
                 badge_key,badge_color,comment_style,discount_percent,profile_frame_key,comment_frame_key
         FROM public.subscription_plans WHERE is_active=true
           AND (starts_at IS NULL OR starts_at<=now()) AND (ends_at IS NULL OR ends_at>now())
         ORDER BY token_price,duration_days`,
      ),
      pool.query(
        `SELECT s.id,s.plan_code_snapshot,s.plan_title_snapshot,s.starts_at,s.ends_at,s.token_cost::text,
                s.benefits_snapshot AS benefits,s.badge_key_snapshot AS badge_key,
                s.badge_color_snapshot AS badge_color,s.comment_style_snapshot AS comment_style,
                s.discount_percent_snapshot AS discount_percent,s.profile_frame_key_snapshot AS profile_frame_key,
                s.comment_frame_key_snapshot AS comment_frame_key,p.free_spins
         FROM public.user_subscriptions s JOIN public.subscription_plans p ON p.id=s.plan_id
         WHERE s.user_id=$1::uuid AND s.status='active' AND s.ends_at>now()
         ORDER BY s.ends_at DESC LIMIT 1`,
        [userId],
      ),
    ]);
    return c.json({plans:plans.rows,current:current.rows[0]??null});
  });

  routes.post('/api/v1/subscriptions/subscribe',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    const body=await c.req.json().catch(()=>null) as {planCode?:unknown;idempotencyKey?:unknown}|null;
    const planCode=typeof body?.planCode==='string'?body.planCode.trim():'';
    const key=typeof body?.idempotencyKey==='string'?body.idempotencyKey.trim():'';
    if(!/^[a-z0-9_-]{2,60}$/.test(planCode)||key.length<8||key.length>160)return c.json({error:'validation_error'},400);
    const replay=await pool.query(
      `SELECT st.subscription_id,s.plan_code_snapshot,s.plan_title_snapshot,s.starts_at,s.ends_at,st.token_amount::text
       FROM public.subscription_transactions st JOIN public.user_subscriptions s ON s.id=st.subscription_id
       WHERE st.user_id=$1::uuid AND st.idempotency_key=$2 LIMIT 1`,
      [userId,key],
    );
    if(replay.rowCount===1)return c.json({success:true,subscription:replay.rows[0],replayed:true});
    const client=await pool.connect();
    try{
      await client.query('BEGIN');
      const account=await client.query('SELECT profile_completed,status FROM public.app_users WHERE id=$1::uuid FOR UPDATE',[userId]);
      if(account.rows[0]?.status!=='active'||account.rows[0]?.profile_completed!==true){
        await client.query('ROLLBACK');return c.json({error:'account_restricted'},403);
      }
      const planResult=await client.query(
        `SELECT * FROM public.subscription_plans WHERE code=$1 AND is_active=true
         AND (starts_at IS NULL OR starts_at<=now()) AND (ends_at IS NULL OR ends_at>now()) FOR UPDATE`,
        [planCode],
      );
      if(planResult.rowCount!==1){await client.query('ROLLBACK');return c.json({error:'subscription_plan_unavailable'},404);}
      const plan=planResult.rows[0];
      const active=await client.query(
        `SELECT id,ends_at FROM public.user_subscriptions WHERE user_id=$1::uuid AND status='active' FOR UPDATE`,
        [userId],
      );
      if(active.rows.length>0&&new Date(active.rows[0].ends_at).getTime()>Date.now()){
        await client.query('ROLLBACK');return c.json({error:'subscription_already_active',endsAt:active.rows[0].ends_at},409);
      }
      if(active.rows.length>0){
        await client.query(`UPDATE public.user_subscriptions SET status='expired',updated_at=now() WHERE id=$1::uuid`,[active.rows[0].id]);
      }
      const price=BigInt(String(plan.token_price));
      let ledgerId:string|null=null;
      if(price>0n){
        await client.query(
          `INSERT INTO public.ledger_accounts(owner_user_id,unit_code,account_kind)
           VALUES($1::uuid,'TOKENS','user')
           ON CONFLICT(owner_user_id,unit_code) WHERE owner_user_id IS NOT NULL DO NOTHING`,[userId],
        );
        const userAccount=await client.query(
          `SELECT a.id,b.balance::text AS balance FROM public.ledger_accounts a
           JOIN public.ledger_account_balances b ON b.account_id=a.id
           WHERE a.owner_user_id=$1::uuid AND a.unit_code='TOKENS' AND a.account_kind='user'
           FOR UPDATE OF a`,[userId],
        );
        const reserve=await client.query(
          `SELECT id FROM public.ledger_accounts WHERE unit_code='TOKENS' AND account_kind='system'
           AND account_code='platform_reserve' FOR UPDATE`,
        );
        if(!userAccount.rows[0]||!reserve.rows[0])throw new Error('subscription_ledger_accounts_missing');
        if(BigInt(userAccount.rows[0].balance??'0')<price){
          await client.query('ROLLBACK');return c.json({error:'insufficient_tokens',requiredTokens:price.toString()},409);
        }
        const tx=await client.query(
          `INSERT INTO public.ledger_transactions
           (unit_code,transaction_type,source_type,source_id,idempotency_key,status,actor_customer_user_id,metadata)
           VALUES('TOKENS','subscription_purchase','subscription',$1,$2,'draft',$3::uuid,$4::jsonb) RETURNING id`,
          [userId,`subscription:${userId}:${key}`,userId,JSON.stringify({planCode,tokenPrice:price.toString()})],
        );
        await client.query(
          `INSERT INTO public.ledger_entries(transaction_id,account_id,unit_code,side,amount)
           VALUES($1::uuid,$2::uuid,'TOKENS','debit',$4::bigint),($1::uuid,$3::uuid,'TOKENS','credit',$4::bigint)`,
          [tx.rows[0].id,userAccount.rows[0].id,reserve.rows[0].id,price.toString()],
        );
        await client.query("UPDATE public.ledger_transactions SET status='posted',posted_at=now() WHERE id=$1::uuid",[tx.rows[0].id]);
        ledgerId=tx.rows[0].id as string;
      }
      const subscription=await client.query(
        `INSERT INTO public.user_subscriptions
         (user_id,plan_id,plan_code_snapshot,plan_title_snapshot,token_cost,starts_at,ends_at,
          benefits_snapshot,badge_key_snapshot,badge_color_snapshot,comment_style_snapshot,discount_percent_snapshot,
          profile_frame_key_snapshot,comment_frame_key_snapshot)
         VALUES($1::uuid,$2::uuid,$3,$4,$5::bigint,now(),now()+($6::int*interval '1 day'),
                $7::jsonb,$8,$9,$10,$11,$12,$13)
         RETURNING id,plan_code_snapshot,plan_title_snapshot,token_cost::text,starts_at,ends_at,
                   benefits_snapshot,badge_key_snapshot,badge_color_snapshot,comment_style_snapshot,discount_percent_snapshot,
                   profile_frame_key_snapshot,comment_frame_key_snapshot`,
        [userId,plan.id,plan.code,plan.title,price.toString(),Number(plan.duration_days),
         JSON.stringify(plan.benefits??[]),plan.badge_key??'member',plan.badge_color??'#7548E8',
         plan.comment_style??'standard',Number(plan.discount_percent??0),plan.profile_frame_key??'none',plan.comment_frame_key??'standard'],
      );
      const subscriptionId=subscription.rows[0].id as string;
      let firstSpinId:string|null=null;
      for(let index=1;index<=Number(plan.free_spins);index++){
        const grant=await client.query(
          `INSERT INTO public.user_free_spins(user_id,source_type,source_id)
           VALUES($1::uuid,'subscription',$2) RETURNING id`,
          [userId,`${subscriptionId}:${index}`],
        );
        if(index===1)firstSpinId=grant.rows[0].id as string;
      }
      await client.query(
        `INSERT INTO public.subscription_transactions(subscription_id,user_id,token_amount,ledger_transaction_id,idempotency_key,status)
         VALUES($1::uuid,$2::uuid,$3::bigint,$4::uuid,$5,'posted')`,
        [subscriptionId,userId,price.toString(),ledgerId,key],
      );
      await client.query(
        `INSERT INTO public.audit_logs(actor_customer_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'subscription.purchased','user_subscription',$2,$3::jsonb)`,
        [userId,subscriptionId,JSON.stringify({planCode,tokenPrice:price.toString(),freeSpins:plan.free_spins})],
      );
      await client.query('COMMIT');
      return c.json({success:true,subscription:subscription.rows[0],freeSpinsGranted:Number(plan.free_spins)});
    }catch(error){
      await client.query('ROLLBACK').catch(()=>undefined);
      if((error as {code?:string})?.code==='23505'){
        const previous=await pool.query(
          `SELECT st.subscription_id,s.plan_code_snapshot,s.plan_title_snapshot,s.starts_at,s.ends_at,st.token_amount::text
           FROM public.subscription_transactions st JOIN public.user_subscriptions s ON s.id=st.subscription_id
           WHERE st.user_id=$1::uuid AND st.idempotency_key=$2 LIMIT 1`,[userId,key],
        );
        if(previous.rowCount===1)return c.json({success:true,subscription:previous.rows[0],replayed:true});
      }
      console.error('Subscription purchase failed',error);
      return c.json({error:'subscription_purchase_failed'},500);
    }finally{client.release();}
  });

  routes.get('/api/v1/admin/subscriptions/plans',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'subscriptions.manage'))return c.json({error:'forbidden'},403);
    const result=await pool.query('SELECT * FROM public.subscription_plans ORDER BY created_at DESC LIMIT 200');
    return c.json({plans:result.rows});
  });

  routes.post('/api/v1/admin/subscriptions/plans',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'subscriptions.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as any;
    const code=typeof body?.code==='string'?body.code.trim():'';
    const title=typeof body?.title==='string'?body.title.trim():'';
    const days=Number(body?.durationDays),price=Number(body?.tokenPrice),spins=Number(body?.freeSpins??0);
    const benefits=Array.isArray(body?.benefits)?body.benefits:[];
    const badgeKey=typeof body?.badgeKey==='string'?body.badgeKey.trim():'member';
    const badgeColor=typeof body?.badgeColor==='string'?body.badgeColor:'#7548E8';
    const commentStyle=typeof body?.commentStyle==='string'?body.commentStyle:'standard';
    const discountPercent=Number(body?.discountPercent??0);
    const profileFrameKey=typeof body?.profileFrameKey==='string'?body.profileFrameKey:'none';
    const commentFrameKey=typeof body?.commentFrameKey==='string'?body.commentFrameKey:'standard';
    if(!/^[a-z0-9_-]{2,60}$/.test(code)||!title||title.length>120||
       !Number.isInteger(days)||days<1||days>3650||!Number.isSafeInteger(price)||price<0||
       !Number.isInteger(spins)||spins<0||spins>100||benefits.length>30||
       benefits.some((v:any)=>typeof v!=='string'||v.length>180)||
       !/^[a-z0-9_-]{2,40}$/.test(badgeKey)||!/^#[0-9A-Fa-f]{6}$/.test(badgeColor)||
       !['standard','highlight','premium_glow','royal'].includes(commentStyle)||
       !Number.isInteger(discountPercent)||discountPercent<0||discountPercent>90||
       !['none','amethyst','royal','aurora','gold'].includes(profileFrameKey)||
       !['standard','ornate','royal','crystal','neon'].includes(commentFrameKey)||
       typeof body?.isActive!=='boolean')return c.json({error:'validation_error'},400);
    try{
      const result=await pool.query(
        `INSERT INTO public.subscription_plans
          (code,title,description,duration_days,token_price,free_spins,benefits,is_active,badge_key,badge_color,comment_style,discount_percent,profile_frame_key,comment_frame_key,created_by,updated_by)
         VALUES($1,$2,$3,$4,$5::bigint,$6,$7::jsonb,$8,$9,$10,$11,$12,$13,$14,$15::uuid,$15::uuid) RETURNING *`,
        [code,title,typeof body.description==='string'?body.description:null,days,String(price),spins,JSON.stringify(benefits),body.isActive,badgeKey,badgeColor,commentStyle,discountPercent,profileFrameKey,commentFrameKey,actor],
      );
      await pool.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'subscription.plan_created','subscription_plan',$2,$3::jsonb)`,
        [actor,result.rows[0].id,JSON.stringify({code,title,days,price,spins})],
      );
      return c.json({plan:result.rows[0]},201);
    }catch(error){
      if((error as {code?:string})?.code==='23505')return c.json({error:'subscription_plan_code_exists'},409);
      console.error('Subscription plan creation failed',error);
      return c.json({error:'subscription_plan_create_failed'},500);
    }
  });

  routes.put('/api/v1/admin/subscriptions/plans/:id',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'subscriptions.manage'))return c.json({error:'forbidden'},403);
    if(!/^[0-9a-f-]{36}$/i.test(c.req.param('id')))return c.json({error:'validation_error'},400);
    const body=await c.req.json().catch(()=>null) as any;
    const days=Number(body?.durationDays),price=Number(body?.tokenPrice),spins=Number(body?.freeSpins??0);
    const benefits=Array.isArray(body?.benefits)?body.benefits:[];
    const badgeKey=typeof body?.badgeKey==='string'?body.badgeKey.trim():'member';
    const badgeColor=typeof body?.badgeColor==='string'?body.badgeColor:'#7548E8';
    const commentStyle=typeof body?.commentStyle==='string'?body.commentStyle:'standard';
    const discountPercent=Number(body?.discountPercent??0);
    const profileFrameKey=typeof body?.profileFrameKey==='string'?body.profileFrameKey:'none';
    const commentFrameKey=typeof body?.commentFrameKey==='string'?body.commentFrameKey:'standard';
    if(!/^[0-9a-f-]{36}$/i.test(c.req.param('id'))||typeof body?.title!=='string'||!body.title.trim()||
       !Number.isInteger(days)||days<1||days>3650||!Number.isSafeInteger(price)||price<0||
       !Number.isInteger(spins)||spins<0||spins>100||benefits.length>30||
       benefits.some((v:any)=>typeof v!=='string'||v.length>180)||
       !/^[a-z0-9_-]{2,40}$/.test(badgeKey)||!/^#[0-9A-Fa-f]{6}$/.test(badgeColor)||
       !['standard','highlight','premium_glow','royal'].includes(commentStyle)||
       !Number.isInteger(discountPercent)||discountPercent<0||discountPercent>90||
       !['none','amethyst','royal','aurora','gold'].includes(profileFrameKey)||
       !['standard','ornate','royal','crystal','neon'].includes(commentFrameKey)||typeof body?.isActive!=='boolean'){
      return c.json({error:'validation_error'},400);
    }
    const result=await pool.query(
      `UPDATE public.subscription_plans SET title=$2,description=$3,duration_days=$4,token_price=$5::bigint,
       free_spins=$6,benefits=$7::jsonb,is_active=$8,badge_key=$9,badge_color=$10,comment_style=$11,
        discount_percent=$12,profile_frame_key=$13,comment_frame_key=$14,updated_by=$15::uuid,updated_at=now()
       WHERE id=$1::uuid RETURNING *`,
      [c.req.param('id'),body.title.trim(),typeof body.description==='string'?body.description:null,
       days,String(price),spins,JSON.stringify(benefits),body.isActive,badgeKey,badgeColor,commentStyle,discountPercent,profileFrameKey,commentFrameKey,actor],
    );
    if(result.rowCount!==1)return c.json({error:'subscription_plan_not_found'},404);
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'subscription.plan_updated','subscription_plan',$2,$3::jsonb)`,
      [actor,result.rows[0].id,JSON.stringify({title:body.title,durationDays:days,tokenPrice:price,freeSpins:spins,isActive:body.isActive})],
    );
    return c.json({plan:result.rows[0]});
  });

  routes.get('/api/v1/referrals/me', async (c) => {
    if (!pool) return c.json({error:'service_not_configured'},503);
    const userId=await verifyCustomer(c,pool);
    if (!userId) return c.json({error:'unauthorized'},401);
    const [account,referrals,summary]=await Promise.all([
      pool.query('SELECT referral_code FROM public.app_users WHERE id=$1::uuid',[userId]),
      pool.query(
        `SELECT r.id,r.status,r.created_at,r.qualified_at,p.display_name
         FROM public.referrals r
         JOIN public.app_users u ON u.id=r.referred_user_id
         LEFT JOIN public.user_profiles p ON p.user_id=u.id
         WHERE r.referrer_user_id=$1::uuid ORDER BY r.created_at DESC LIMIT 100`,
        [userId],
      ),
      pool.query(
        `SELECT count(*)::int AS total,
                count(*) FILTER(WHERE status='pending')::int AS pending,
                count(*) FILTER(WHERE status='qualified')::int AS qualified,
                count(*) FILTER(WHERE status='rejected')::int AS rejected,
                (SELECT COALESCE(SUM(amount),0)::text FROM public.referral_reward_records
                 WHERE user_id=$1::uuid AND reward_type='TOKENS') AS tokens_earned,
                (SELECT COALESCE(SUM(amount),0)::text FROM public.referral_reward_records
                 WHERE user_id=$1::uuid AND reward_type='FREE_SPIN') AS free_spins_earned
         FROM public.referrals WHERE referrer_user_id=$1::uuid`,
        [userId],
      ),
    ]);
    return c.json({
      referralCode:account.rows[0]?.referral_code??null,
      referrals:referrals.rows,
      summary:summary.rows[0]??{total:0,pending:0,qualified:0,rejected:0},
    });
  });

  routes.get('/api/v1/economy/topups/settings', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    if (!await verifyCustomer(c, pool)) return c.json({ error: 'unauthorized' }, 401);
    const result = await pool.query(
      'SELECT price_syp_per_token::text,sham_cash_instructions,sham_cash_payment_url,enabled FROM public.token_topup_settings WHERE id=1',
    );
    return c.json({ settings: result.rows[0] ?? null });
  });

  routes.post('/api/v1/economy/topups', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId = await verifyCustomer(c, pool);
    if (!userId) return c.json({ error: 'unauthorized' }, 401);
    const body = await c.req.json().catch(() => ({})) as {
      mode?: unknown; amountSyp?: unknown; tokens?: unknown; transferReference?: unknown; note?: unknown;
    };
    const reference = typeof body?.transferReference === 'string' ? body.transferReference.trim() : '';
    if (reference.length < 4 || reference.length > 120 ||
        (body?.note !== undefined && (typeof body.note !== 'string' || body.note.length > 500))) {
      return c.json({ error: 'validation_error' }, 400);
    }
    const profile = await pool.query('SELECT profile_completed FROM public.app_users WHERE id=$1::uuid',[userId]);
    if (profile.rows[0]?.profile_completed !== true) return c.json({ error:'profile_incomplete' },403);
    const settings = await pool.query('SELECT price_syp_per_token,enabled FROM public.token_topup_settings WHERE id=1');
    const rawPrice = settings.rows[0]?.price_syp_per_token;
    if (!settings.rows[0]?.enabled || rawPrice === null || rawPrice === undefined) {
      return c.json({ error: 'topups_unavailable' }, 409);
    }
    const price = BigInt(String(rawPrice));
    let tokens: bigint | null = null;
    let amount: bigint | null = null;
    if (body?.mode === 'tokens') {
      tokens = positiveInt(body.tokens);
      if (tokens) amount = tokens * price;
    } else if (body?.mode === 'amount') {
      amount = positiveInt(body.amountSyp);
      if (amount && amount % price === 0n) {
        tokens = amount / price;
      }
    }
    if (tokens === null || amount === null || amount <= 0n || amount > 9007199254740991n) {
      return c.json({ error: 'invalid_topup_amount' }, 400);
    }
    try {
      const result = await pool.query(
        `INSERT INTO public.token_topup_orders
         (user_id,request_mode,requested_amount_syp,requested_tokens,exchange_rate_syp_per_token,
          payable_amount_syp,tokens_to_credit,unconverted_amount_syp,transfer_reference,user_note,
          credit_unit_code,wallet_amount_syp)
         VALUES($1::uuid,$2,$3,$4,$5,$6,$7,0,$8,$9,$10,$11)
         RETURNING id,status,credit_unit_code,payable_amount_syp::text,tokens_to_credit::text,
                   wallet_amount_syp::text,exchange_rate_syp_per_token::text,created_at`,
        [userId,body.mode,body.mode==='amount'?amount.toString():null,body.mode==='tokens'?tokens.toString():null,
         price.toString(),amount.toString(),tokens.toString(),reference,
         typeof body.note==='string'?body.note:null,'TOKENS','0'],
      );
      return c.json({ order: result.rows[0] }, 201);
    } catch (error) {
      if ((error as { code?: string })?.code === '23505') return c.json({ error: 'transfer_reference_already_used' }, 409);
      console.error('Topup order failed', error);
      return c.json({ error: 'topup_request_failed' }, 500);
    }
  });

  routes.post('/api/v1/economy/wallet/convert', async (c) => {
    if (!pool) return c.json({ error:'service_not_configured' },503);
    const userId = await verifyCustomer(c,pool);
    if (!userId) return c.json({ error:'unauthorized' },401);
    const body = await c.req.json().catch(()=>null) as { amountSyp?:unknown; idempotencyKey?:unknown } | null;
    const amount = positiveInt(body?.amountSyp);
    const key = typeof body?.idempotencyKey==='string' ? body.idempotencyKey.trim() : '';
    if (!amount || key.length<8 || key.length>160) return c.json({ error:'validation_error' },400);
    const previous = await pool.query(
      `SELECT wallet_amount_syp::text,tokens_credited::text,exchange_rate_syp_per_token::text
       FROM public.wallet_token_conversions WHERE user_id=$1::uuid AND idempotency_key=$2`,
      [userId,key],
    );
    if (previous.rowCount===1) return c.json({ success:true,conversion:previous.rows[0],replayed:true });
    const settings = await pool.query('SELECT price_syp_per_token,enabled FROM public.token_topup_settings WHERE id=1');
    const rawPrice=settings.rows[0]?.price_syp_per_token;
    if (!settings.rows[0]?.enabled || rawPrice===null || rawPrice===undefined) return c.json({error:'conversion_unavailable'},409);
    const rate=BigInt(String(rawPrice));
    const tokens=amount/rate;
    const debitAmount=tokens*rate;
    if(tokens<=0n) return c.json({error:'amount_below_one_token'},400);
    const client=await pool.connect();
    try {
      await client.query('BEGIN');
      await client.query(
        `INSERT INTO public.ledger_accounts(owner_user_id,unit_code,account_kind)
         VALUES($1::uuid,'WALLET','user'),($1::uuid,'TOKENS','user')
         ON CONFLICT(owner_user_id,unit_code) WHERE owner_user_id IS NOT NULL DO NOTHING`,
        [userId],
      );
      const accountRows=await client.query(
        `SELECT a.id,a.unit_code,b.balance::text AS balance
         FROM public.ledger_accounts a JOIN public.ledger_account_balances b ON b.account_id=a.id
         WHERE a.owner_user_id=$1::uuid AND a.unit_code IN ('WALLET','TOKENS')
         FOR UPDATE OF a`,
        [userId],
      );
      const wallet=accountRows.rows.find((row:any)=>row.unit_code==='WALLET');
      const tokenAccount=accountRows.rows.find((row:any)=>row.unit_code==='TOKENS');
      if(!wallet||!tokenAccount) throw new Error('wallet_accounts_missing');
      const balance=BigInt(wallet.balance ?? '0');
      if(balance<debitAmount) {
        await client.query('ROLLBACK');
        return c.json({error:'insufficient_wallet_balance',availableSyp:balance.toString()},409);
      }
      const reserve=await client.query(
        `SELECT id FROM public.ledger_accounts WHERE account_kind='system' AND account_code='platform_reserve' AND unit_code='WALLET' FOR UPDATE`,
      );
      const issuance=await client.query(
        `SELECT id FROM public.ledger_accounts WHERE account_kind='system' AND account_code='tokens_issuance' AND unit_code='TOKENS' FOR UPDATE`,
      );
      if(!reserve.rows[0]||!issuance.rows[0]) throw new Error('wallet_system_accounts_missing');
      const conversionId=randomUUID();
      const walletTx=await client.query(
        `INSERT INTO public.ledger_transactions
         (unit_code,transaction_type,source_type,source_id,idempotency_key,status,actor_customer_user_id,metadata)
         VALUES('WALLET','wallet_to_tokens_debit','wallet_token_conversion',$1,$2,'draft',$3::uuid,$4::jsonb) RETURNING id`,
        [conversionId,`wallet-convert:${key}:wallet`,userId,JSON.stringify({amountSyp:debitAmount.toString(),rate:rate.toString()})],
      );
      const tokenTx=await client.query(
        `INSERT INTO public.ledger_transactions
         (unit_code,transaction_type,source_type,source_id,idempotency_key,status,actor_customer_user_id,metadata)
         VALUES('TOKENS','wallet_to_tokens_credit','wallet_token_conversion',$1,$2,'draft',$3::uuid,$4::jsonb) RETURNING id`,
        [`${conversionId}:tokens`,`wallet-convert:${key}:tokens`,userId,JSON.stringify({tokens:tokens.toString(),rate:rate.toString()})],
      );
      await client.query(
        `INSERT INTO public.ledger_entries(transaction_id,account_id,unit_code,side,amount)
         VALUES($1::uuid,$2::uuid,'WALLET','debit',$4::bigint),($1::uuid,$3::uuid,'WALLET','credit',$4::bigint)`,
        [walletTx.rows[0].id,wallet.id,reserve.rows[0].id,debitAmount.toString()],
      );
      await client.query(
        `INSERT INTO public.ledger_entries(transaction_id,account_id,unit_code,side,amount)
         VALUES($1::uuid,$2::uuid,'TOKENS','debit',$4::bigint),($1::uuid,$3::uuid,'TOKENS','credit',$4::bigint)`,
        [tokenTx.rows[0].id,issuance.rows[0].id,tokenAccount.id,tokens.toString()],
      );
      await client.query("UPDATE public.ledger_transactions SET status='posted',posted_at=now() WHERE id=$1::uuid",[walletTx.rows[0].id]);
      await client.query("UPDATE public.ledger_transactions SET status='posted',posted_at=now() WHERE id=$1::uuid",[tokenTx.rows[0].id]);
      await client.query(
        `INSERT INTO public.wallet_token_conversions
         (id,user_id,wallet_amount_syp,exchange_rate_syp_per_token,tokens_credited,
          wallet_ledger_transaction_id,token_ledger_transaction_id,idempotency_key)
         VALUES($1::uuid,$2::uuid,$3::bigint,$4::bigint,$5::bigint,$6::uuid,$7::uuid,$8)`,
        [conversionId,userId,debitAmount.toString(),rate.toString(),tokens.toString(),walletTx.rows[0].id,tokenTx.rows[0].id,key],
      );
      await client.query(
        `INSERT INTO public.audit_logs(actor_customer_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'economy.wallet_converted','wallet_token_conversion',$2,$3::jsonb)`,
        [userId,conversionId,JSON.stringify({walletAmountSyp:debitAmount.toString(),tokens:tokens.toString(),rate:rate.toString()})],
      );
      await client.query('COMMIT');
      return c.json({success:true,conversion:{id:conversionId,wallet_amount_syp:debitAmount.toString(),
        tokens_credited:tokens.toString(),exchange_rate_syp_per_token:rate.toString(),
        remaining_wallet_syp:(balance-debitAmount).toString()}});
    } catch(error) {
      await client.query('ROLLBACK').catch(()=>undefined);
      if((error as {code?:string})?.code==='23505') {
        const replay=await pool.query(
          `SELECT wallet_amount_syp::text,tokens_credited::text,exchange_rate_syp_per_token::text
           FROM public.wallet_token_conversions WHERE user_id=$1::uuid AND idempotency_key=$2`,
          [userId,key],
        );
        if(replay.rowCount===1)return c.json({success:true,conversion:replay.rows[0],replayed:true});
      }
      console.error('Wallet conversion failed',error);
      return c.json({error:'wallet_conversion_failed'},500);
    } finally { client.release(); }
  });

  routes.get('/api/v1/economy/topups', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId = await verifyCustomer(c, pool);
    if (!userId) return c.json({ error: 'unauthorized' }, 401);
    const result = await pool.query(
      `SELECT id,request_mode,credit_unit_code,payable_amount_syp::text,tokens_to_credit::text,wallet_amount_syp::text,
              exchange_rate_syp_per_token::text,transfer_reference,status,admin_note,created_at,reviewed_at
       FROM public.token_topup_orders WHERE user_id=$1::uuid ORDER BY created_at DESC LIMIT 50`,
      [userId],
    );
    return c.json({ orders: result.rows });
  });

  routes.get('/api/v1/admin/users/search', async (c) => {
    if (!pool) return c.json({ error:'service_not_configured' },503);
    const actor = await adminId(c,jwks,issuer);
    if (!actor) return c.json({ error:'unauthorized' },401);
    if (!await can(pool,actor,'users.read')) return c.json({ error:'forbidden' },403);
    const query = (c.req.query('q') ?? '').trim();
    if (query.length < 3 || query.length > 40) return c.json({ users:[] });
    const phone = normalizeSyrianPhone(query);
    const result = await pool.query(
      `SELECT u.id,u.phone_e164,u.status,u.profile_completed,p.display_name
       FROM public.app_users u LEFT JOIN public.user_profiles p ON p.user_id=u.id
       WHERE ($1::text IS NOT NULL AND u.phone_e164=$1)
          OR u.phone_e164 LIKE $2
       ORDER BY u.created_at DESC LIMIT 20`,
      [phone, `%${(phone ? phone.slice(4) : query.replace(/[^0-9]/g,'').replace(/^0/,'9'))}%`],
    );
    return c.json({ users:result.rows });
  });

  routes.get('/api/v1/admin/topups', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c,jwks,issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool,actor,'topups.read')) return c.json({ error: 'forbidden' }, 403);
    const status = c.req.query('status') || null;
    const result = await pool.query(
      `SELECT o.id,o.request_mode,o.requested_amount_syp::text,o.requested_tokens::text,
              o.payable_amount_syp::text,o.tokens_to_credit::text,o.wallet_amount_syp::text,o.credit_unit_code,o.exchange_rate_syp_per_token::text,
              o.transfer_reference,o.user_note,o.status,o.admin_note,o.created_at,o.reviewed_at,
              u.id AS user_id,u.phone_e164,p.display_name
       FROM public.token_topup_orders o JOIN public.app_users u ON u.id=o.user_id
       LEFT JOIN public.user_profiles p ON p.user_id=u.id
       WHERE ($1::text IS NULL OR o.status=$1)
       ORDER BY CASE WHEN o.status='pending' THEN 0 ELSE 1 END,o.created_at DESC LIMIT 200`,
      [status],
    );
    return c.json({ orders: result.rows });
  });

  routes.post('/api/v1/admin/topups/:id/review', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c,jwks,issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool,actor,'topups.review')) return c.json({ error: 'forbidden' }, 403);
    const body = await c.req.json().catch(() => ({})) as { decision?: unknown; note?: unknown };
    if (!['approve','reject'].includes(String(body?.decision)) ||
        (body?.note !== undefined && (typeof body.note !== 'string' || body.note.length > 500))) {
      return c.json({ error: 'validation_error' }, 400);
    }
    if (!/^[0-9a-f-]{36}$/i.test(c.req.param('id'))) return c.json({ error:'validation_error' },400);
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const found = await client.query('SELECT * FROM public.token_topup_orders WHERE id=$1::uuid FOR UPDATE',[c.req.param('id')]);
      if (found.rowCount !== 1) { await client.query('ROLLBACK'); return c.json({ error: 'topup_not_found' },404); }
      const order = found.rows[0];
      if (order.status !== 'pending') { await client.query('ROLLBACK'); return c.json({ error: 'topup_already_reviewed' },409); }
      if (body?.decision === 'reject') {
        await client.query(
          `UPDATE public.token_topup_orders SET status='rejected',admin_note=$2,reviewed_by=$3::uuid,
           reviewed_at=now(),updated_at=now() WHERE id=$1::uuid`,
          [order.id,body.note ?? null,actor],
        );
        await client.query(
          `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
           VALUES($1::uuid,'economy.topup_rejected','token_topup_order',$2,$3::jsonb)`,
          [actor,order.id,JSON.stringify({userId:order.user_id,reference:order.transfer_reference})],
        );
        await client.query('COMMIT');
        return c.json({ success: true, status: 'rejected' });
      }
      const unitCode = order.credit_unit_code === 'WALLET' ? 'WALLET' : 'TOKENS';
      const systemCode = unitCode === 'WALLET' ? 'platform_reserve' : 'tokens_issuance';
      const creditAmount = unitCode === 'WALLET' ? String(order.wallet_amount_syp) : String(order.tokens_to_credit);
      const txType = unitCode === 'WALLET' ? 'manual_wallet_topup' : 'manual_topup_credit';
      await client.query(
        `INSERT INTO public.ledger_accounts(owner_user_id,unit_code,account_kind)
         VALUES($1::uuid,$2,'user')
         ON CONFLICT(owner_user_id,unit_code) WHERE owner_user_id IS NOT NULL DO NOTHING`,
        [order.user_id,unitCode],
      );
      const accounts = await client.query(
        `SELECT id,account_kind FROM public.ledger_accounts WHERE unit_code=$2 AND
         ((owner_user_id=$1::uuid AND account_kind='user') OR (account_code=$3 AND account_kind='system'))
         FOR UPDATE`,[order.user_id,unitCode,systemCode],
      );
      const userAccount = accounts.rows.find((row: any) => row.account_kind==='user');
      const issuance = accounts.rows.find((row: any) => row.account_kind==='system');
      if (!userAccount || !issuance) throw new Error('topup_ledger_accounts_missing');
      const tx = await client.query(
        `INSERT INTO public.ledger_transactions
         (unit_code,transaction_type,source_type,source_id,idempotency_key,status,actor_user_id,metadata)
         VALUES($1,$2,'token_topup_order',$3,$4,'draft',$5::uuid,$6::jsonb) RETURNING id`,
        [unitCode,txType,order.id,`topup:${order.id}`,actor,JSON.stringify({
          transferReference:order.transfer_reference,amountSyp:String(order.payable_amount_syp),
          rate:String(order.exchange_rate_syp_per_token),creditUnit:unitCode,
        })],
      );
      await client.query(
        `INSERT INTO public.ledger_entries(transaction_id,account_id,unit_code,side,amount)
         VALUES($1::uuid,$2::uuid,$4,'debit',$6::bigint),($1::uuid,$3::uuid,$4,'credit',$6::bigint)`,
        [tx.rows[0].id,issuance.id,userAccount.id,unitCode,unitCode,creditAmount],
      );
      await client.query("UPDATE public.ledger_transactions SET status='posted',posted_at=now() WHERE id=$1::uuid",[tx.rows[0].id]);
      await client.query(
        `UPDATE public.token_topup_orders SET status='approved',admin_note=$2,reviewed_by=$3::uuid,
         reviewed_at=now(),ledger_transaction_id=$4::uuid,updated_at=now() WHERE id=$1::uuid`,
        [order.id,body.note ?? null,actor,tx.rows[0].id],
      );
      await client.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'economy.topup_approved','token_topup_order',$2,$3::jsonb)`,
        [actor,order.id,JSON.stringify({userId:order.user_id,creditUnit:unitCode,creditedAmount:creditAmount,ledgerTransactionId:tx.rows[0].id})],
      );
      await client.query('COMMIT');
      return c.json({ success:true,status:'approved',creditUnit:unitCode,creditedAmount:creditAmount });
    } catch (error) {
      await client.query('ROLLBACK').catch(()=>undefined);
      console.error('Topup review failed',error);
      return c.json({ error:'topup_review_failed' },500);
    } finally { client.release(); }
  });

  routes.post('/api/v1/admin/free-spins/grant', async (c) => {
    if (!pool) return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if (!actor) return c.json({error:'unauthorized'},401);
    if (!await can(pool,actor,'wheel.manage')) return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as {
      userId?:unknown; count?:unknown; reason?:unknown; idempotencyKey?:unknown;
    }|null;
    const count=Number(body?.count);
    if (typeof body?.userId!=='string'||!/^[0-9a-f-]{36}$/i.test(body.userId)||
        !Number.isInteger(count)||count<1||count>100||
        typeof body?.reason!=='string'||body.reason.trim().length<3||body.reason.length>500||
        typeof body?.idempotencyKey!=='string'||body.idempotencyKey.length<8||body.idempotencyKey.length>160) {
      return c.json({error:'validation_error'},400);
    }
    const client=await pool.connect();
    try {
      await client.query('BEGIN');
      const user=await client.query("SELECT id FROM public.app_users WHERE id=$1::uuid AND status='active' FOR UPDATE",[body.userId]);
      if(user.rowCount!==1){await client.query('ROLLBACK');return c.json({error:'user_not_found'},404);}
      const inserted=await client.query(
        `INSERT INTO public.user_free_spins(user_id,source_type,source_id,granted_by)
         SELECT $1::uuid,'admin',$2||':'||n::text,$3::uuid
         FROM generate_series(1,$4::int) AS gs(n)
         ON CONFLICT(user_id,source_type,source_id) DO NOTHING
         RETURNING id`,
        [body.userId,body.idempotencyKey,actor,count],
      );
      if(inserted.rowCount!==count){await client.query('ROLLBACK');return c.json({error:'grant_already_processed'},409);}
      await client.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'wheel.free_spins_granted','app_user',$2,$3::jsonb)`,
        [actor,body.userId,JSON.stringify({count,reason:body.reason,idempotencyKey:body.idempotencyKey})],
      );
      await client.query('COMMIT');
      return c.json({success:true,granted:count});
    } catch(error) {
      await client.query('ROLLBACK').catch(()=>undefined);
      console.error('Free spin grant failed',error);
      return c.json({error:'free_spin_grant_failed'},500);
    } finally {client.release();}
  });

  routes.get('/api/v1/admin/economy/topup-settings', async (c) => {
    if (!pool) return c.json({ error:'service_not_configured' },503);
    const actor = await adminId(c,jwks,issuer);
    if (!actor) return c.json({ error:'unauthorized' },401);
    if (!await can(pool,actor,'economy.settings')) return c.json({ error:'forbidden' },403);
    const result = await pool.query(
      'SELECT price_syp_per_token::text,sham_cash_instructions,sham_cash_payment_url,enabled,updated_at FROM public.token_topup_settings WHERE id=1',
    );
    return c.json({ settings:result.rows[0] ?? null });
  });

  routes.put('/api/v1/admin/economy/topup-settings', async (c) => {
    if (!pool) return c.json({ error:'service_not_configured' },503);
    const actor = await adminId(c,jwks,issuer);
    if (!actor) return c.json({ error:'unauthorized' },401);
    if (!await can(pool,actor,'economy.settings')) return c.json({ error:'forbidden' },403);
    const body = await c.req.json().catch(()=>null) as {
      priceSypPerToken?:unknown; instructions?:unknown; paymentUrl?:unknown; enabled?:unknown;
    } | null;
    const price = body?.priceSypPerToken === null ? null : positiveInt(body?.priceSypPerToken);
    if ((body?.priceSypPerToken !== null && !price) ||
        (body?.instructions !== undefined && body.instructions !== null &&
         (typeof body.instructions!=='string' || body.instructions.length>2000)) ||
        (body?.paymentUrl !== undefined && body.paymentUrl !== null &&
         (typeof body.paymentUrl!=='string' || !/^https:\/\//.test(body.paymentUrl))) ||
        typeof body?.enabled!=='boolean' || (body.enabled && !price)) {
      return c.json({ error:'validation_error' },400);
    }
    const result = await pool.query(
      `UPDATE public.token_topup_settings SET price_syp_per_token=$1::bigint,
       sham_cash_instructions=$2,sham_cash_payment_url=$3,enabled=$4,updated_by=$5::uuid,updated_at=now()
       WHERE id=1 RETURNING price_syp_per_token::text,sham_cash_instructions,sham_cash_payment_url,enabled`,
      [price?.toString() ?? null,body.instructions ?? null,body.paymentUrl ?? null,body.enabled,actor],
    );
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'economy.topup_settings_updated','token_topup_settings','1',$2::jsonb)`,
      [actor,JSON.stringify(result.rows[0])],
    );
    return c.json({ settings:result.rows[0] });
  });

  routes.post('/api/v1/admin/tokens/adjust', async (c) => {
    if (!pool) return c.json({ error:'service_not_configured' },503);
    const actor = await adminId(c,jwks,issuer);
    if (!actor) return c.json({ error:'unauthorized' },401);
    if (!await can(pool,actor,'tokens.adjust')) return c.json({ error:'forbidden' },403);
    const body = await c.req.json().catch(()=>null) as {
      userId?:unknown; tokens?:unknown; reason?:unknown; idempotencyKey?:unknown;
    } | null;
    const tokens = positiveInt(body?.tokens);
    if (typeof body?.userId!=='string' || !/^[0-9a-f-]{36}$/i.test(body.userId) || !tokens ||
        typeof body?.reason!=='string' || body.reason.trim().length<3 || body.reason.length>500 ||
        typeof body?.idempotencyKey!=='string' || body.idempotencyKey.length<8 || body.idempotencyKey.length>160) {
      return c.json({ error:'validation_error' },400);
    }
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const user = await client.query('SELECT id FROM public.app_users WHERE id=$1::uuid AND status<>' + "'closed'" + ' FOR UPDATE',[body.userId]);
      if (user.rowCount!==1) { await client.query('ROLLBACK'); return c.json({error:'user_not_found'},404); }
      await client.query(
        `INSERT INTO public.ledger_accounts(owner_user_id,unit_code,account_kind)
         VALUES($1::uuid,'TOKENS','user')
         ON CONFLICT(owner_user_id,unit_code) WHERE owner_user_id IS NOT NULL DO NOTHING`,[body.userId],
      );
      const accounts = await client.query(
        `SELECT id,account_kind FROM public.ledger_accounts WHERE unit_code='TOKENS' AND
         ((owner_user_id=$1::uuid AND account_kind='user') OR (account_code='tokens_issuance' AND account_kind='system')) FOR UPDATE`,
        [body.userId],
      );
      const userAccount=accounts.rows.find((row:any)=>row.account_kind==='user');
      const issuance=accounts.rows.find((row:any)=>row.account_kind==='system');
      if(!userAccount||!issuance) throw new Error('token_accounts_missing');
      const adjustmentId=randomUUID();
      const tx=await client.query(
        `INSERT INTO public.ledger_transactions
         (unit_code,transaction_type,source_type,source_id,idempotency_key,status,actor_user_id,metadata)
         VALUES('TOKENS','admin_manual_credit','token_manual_adjustment',$1,$2,'draft',$3::uuid,$4::jsonb) RETURNING id`,
        [adjustmentId,body.idempotencyKey,actor,JSON.stringify({userId:body.userId,reason:body.reason.trim()})],
      );
      await client.query(
        `INSERT INTO public.ledger_entries(transaction_id,account_id,unit_code,side,amount)
         VALUES($1::uuid,$2::uuid,'TOKENS','debit',$4::bigint),($1::uuid,$3::uuid,'TOKENS','credit',$4::bigint)`,
        [tx.rows[0].id,issuance.id,userAccount.id,tokens.toString()],
      );
      await client.query("UPDATE public.ledger_transactions SET status='posted',posted_at=now() WHERE id=$1::uuid",[tx.rows[0].id]);
      await client.query(
        `INSERT INTO public.token_manual_adjustments
         (id,user_id,admin_user_id,token_amount,reason,idempotency_key,ledger_transaction_id)
         VALUES($1::uuid,$2::uuid,$3::uuid,$4::bigint,$5,$6,$7::uuid)`,
        [adjustmentId,body.userId,actor,tokens.toString(),body.reason.trim(),body.idempotencyKey,tx.rows[0].id],
      );
      await client.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'economy.tokens_manual_adjustment','app_user',$2,$3::jsonb)`,
        [actor,body.userId,JSON.stringify({tokens:tokens.toString(),reason:body.reason.trim(),transactionId:tx.rows[0].id})],
      );
      await client.query('COMMIT');
      return c.json({success:true,tokensAdded:tokens.toString(),transactionId:tx.rows[0].id});
    } catch(error) {
      await client.query('ROLLBACK').catch(()=>undefined);
      if((error as {code?:string})?.code==='23505') return c.json({error:'idempotency_key_already_used'},409);
      console.error('Manual token adjustment failed',error);
      return c.json({error:'token_adjustment_failed'},500);
    } finally { client.release(); }
  });


  routes.get('/api/v1/wheel', async (c) => {
    if (!pool) return c.json({error:'service_not_configured'},503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    const profile=await pool.query('SELECT profile_completed FROM public.app_users WHERE id=$1::uuid',[userId]);
    if(profile.rows[0]?.profile_completed!==true)return c.json({error:'profile_incomplete'},403);
    const configResult=await pool.query(
      `SELECT c.title,c.enabled,c.token_cost::text,c.daily_free_spins,c.current_version_id,
              v.version_number
       FROM public.wheel_configs c LEFT JOIN public.wheel_probability_versions v ON v.id=c.current_version_id
       WHERE c.id=1`,
    );
    const config=configResult.rows[0];
    if(!config || !config.enabled || !config.current_version_id) {
      return c.json({wheel:{enabled:false,title:config?.title??'عجلة جوائز HALAWIN',tokenCost:config?.token_cost??'0',dailyFreeSpins:config?.daily_free_spins??0},segments:[]});
    }
    const [segmentsResult,grantsResult,dailyResult,balancesResult]=await Promise.all([
      pool.query(
        `SELECT s.id,s.code,s.label,s.prize_type,s.prize_value::text,s.probability_bps,s.image_url,
                CASE WHEN s.inventory_id IS NULL OR i.stock_total IS NULL THEN true
                     ELSE i.stock_remaining>0 END AS available
         FROM public.wheel_segments s
         LEFT JOIN public.wheel_prize_inventory i ON i.id=s.inventory_id
         WHERE s.version_id=$1::uuid AND s.is_active=true
           AND (s.starts_at IS NULL OR s.starts_at<=now())
           AND (s.ends_at IS NULL OR s.ends_at>now())
           AND (s.inventory_id IS NULL OR i.is_active=true)
         ORDER BY s.code`,
        [config.current_version_id],
      ),
      pool.query(
        `SELECT count(*)::int AS count FROM public.user_free_spins
         WHERE user_id=$1::uuid AND consumed_at IS NULL AND (expires_at IS NULL OR expires_at>now())`,
        [userId],
      ),
      pool.query(
        'SELECT used_count FROM public.wheel_daily_spin_usage WHERE user_id=$1::uuid AND spin_date=CURRENT_DATE',
        [userId],
      ),
      pool.query(
        `SELECT unit_code,balance::text FROM public.ledger_account_balances
         WHERE owner_user_id=$1::uuid AND unit_code IN ('TOKENS','WALLET','POINTS')`,
        [userId],
      ),
    ]);
    const available=segmentsResult.rows.filter((row:any)=>row.available);
    const totalWeight=available.reduce((sum:number,row:any)=>sum+Number(row.probability_bps),0);
    const segments=available.map((row:any)=>({
      id:row.id,code:row.code,label:row.label,prizeType:row.prize_type,
      prizeValue:row.prize_value,probabilityBps:row.probability_bps,
      effectiveProbability:totalWeight>0?Number(row.probability_bps)/totalWeight:0,
      imageUrl:row.image_url,
    }));
    const balanceMap:Record<string,string>={};
    for(const row of balancesResult.rows)balanceMap[row.unit_code]=row.balance;
    const dailyUsed=dailyResult.rows[0]?.used_count??0;
    return c.json({
      wheel:{enabled:true,title:config.title,tokenCost:config.token_cost,dailyFreeSpins:config.daily_free_spins,
        dailyFreeRemaining:Math.max(0,Number(config.daily_free_spins)-Number(dailyUsed)),
        grantedFreeSpins:Number(grantsResult.rows[0]?.count??0),version:config.version_number,
        tokenBalance:balanceMap.TOKENS??'0',walletBalance:balanceMap.WALLET??'0'},
      segments,
    });
  });

  routes.get('/api/v1/wheel/history', async (c) => {
    if(!pool)return c.json({error:'service_not_configured'},503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    const result=await pool.query(
      `SELECT id,result_snapshot,free_spin_source,token_cost::text,created_at
       FROM public.wheel_spins WHERE user_id=$1::uuid ORDER BY created_at DESC LIMIT 30`,
      [userId],
    );
    return c.json({spins:result.rows});
  });

  routes.post('/api/v1/wheel/spin', async (c) => {
    if(!pool)return c.json({error:'service_not_configured'},503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    const body=await c.req.json().catch(()=>null) as {idempotencyKey?:unknown}|null;
    const key=typeof body?.idempotencyKey==='string'?body.idempotencyKey.trim():'';
    if(key.length<8||key.length>160)return c.json({error:'idempotency_key_required'},400);
    const replay=await pool.query(
      `SELECT id,result_snapshot,free_spin_source,token_cost::text,created_at
       FROM public.wheel_spins WHERE user_id=$1::uuid AND idempotency_key=$2`,
      [userId,key],
    );
    if(replay.rowCount===1)return c.json({success:true,spin:replay.rows[0],replayed:true});
    const client=await pool.connect();
    try{
      await client.query('BEGIN');
      const profile=await client.query('SELECT profile_completed FROM public.app_users WHERE id=$1::uuid FOR UPDATE',[userId]);
      if(profile.rows[0]?.profile_completed!==true){await client.query('ROLLBACK');return c.json({error:'profile_incomplete'},403);}
      const cfg=await client.query('SELECT * FROM public.wheel_configs WHERE id=1 FOR UPDATE');
      const config=cfg.rows[0];
      if(!config?.enabled||!config.current_version_id){await client.query('ROLLBACK');return c.json({error:'wheel_unavailable'},409);}
      const previous=await client.query(
        'SELECT id,result_snapshot FROM public.wheel_spins WHERE user_id=$1::uuid AND idempotency_key=$2',
        [userId,key],
      );
      if(previous.rowCount===1){await client.query('COMMIT');return c.json({success:true,spin:previous.rows[0],replayed:true});}

      let freeSource:'granted'|'daily'|'tokens'='tokens';
      let freeGrantId:string|null=null;
      const grant=await client.query(
        `SELECT id FROM public.user_free_spins
         WHERE user_id=$1::uuid AND consumed_at IS NULL AND (expires_at IS NULL OR expires_at>now())
         ORDER BY expires_at NULLS LAST,created_at FOR UPDATE SKIP LOCKED LIMIT 1`,
        [userId],
      );
      if(grant.rowCount===1){
        freeSource='granted';freeGrantId=grant.rows[0].id;
      }else{
        await client.query(
          `INSERT INTO public.wheel_daily_spin_usage(user_id,spin_date,used_count)
           VALUES($1::uuid,CURRENT_DATE,0) ON CONFLICT(user_id,spin_date) DO NOTHING`,
          [userId],
        );
        const daily=await client.query(
          'SELECT used_count FROM public.wheel_daily_spin_usage WHERE user_id=$1::uuid AND spin_date=CURRENT_DATE FOR UPDATE',
          [userId],
        );
        if(Number(daily.rows[0]?.used_count??0)<Number(config.daily_free_spins)){
          freeSource='daily';
          await client.query(
            'UPDATE public.wheel_daily_spin_usage SET used_count=used_count+1,updated_at=now() WHERE user_id=$1::uuid AND spin_date=CURRENT_DATE',
            [userId],
          );
        }
      }

      let userTokenAccount:any=null;
      let reserveTokenAccount:any=null;
      if(freeSource==='tokens'){
        const cost=BigInt(String(config.token_cost));
        if(cost<=0n){await client.query('ROLLBACK');return c.json({error:'paid_spins_disabled'},409);}
        await client.query(
          `INSERT INTO public.ledger_accounts(owner_user_id,unit_code,account_kind)
           VALUES($1::uuid,'TOKENS','user')
           ON CONFLICT(owner_user_id,unit_code) WHERE owner_user_id IS NOT NULL DO NOTHING`,
          [userId],
        );
        const tokenAccount=await client.query(
          `SELECT a.id,b.balance::text AS balance FROM public.ledger_accounts a
           JOIN public.ledger_account_balances b ON b.account_id=a.id
           WHERE a.owner_user_id=$1::uuid AND a.unit_code='TOKENS' FOR UPDATE OF a`,
          [userId],
        );
        userTokenAccount=tokenAccount.rows[0];
        if(!userTokenAccount||BigInt(userTokenAccount.balance??'0')<cost){
          await client.query('ROLLBACK');
          return c.json({error:'insufficient_tokens',requiredTokens:String(cost)},409);
        }
        const reserve=await client.query(
          `SELECT id FROM public.ledger_accounts WHERE account_kind='system'
           AND account_code='platform_reserve' AND unit_code='TOKENS' FOR UPDATE`,
        );
        reserveTokenAccount=reserve.rows[0];
        if(!reserveTokenAccount)throw new Error('token_reserve_account_missing');
      }

      const segmentResult=await client.query(
        `SELECT s.*,CASE WHEN s.inventory_id IS NULL OR i.stock_total IS NULL THEN true
                         ELSE i.stock_remaining>0 END AS available
         FROM public.wheel_segments s
         LEFT JOIN public.wheel_prize_inventory i ON i.id=s.inventory_id
         WHERE s.version_id=$1::uuid AND s.is_active=true
           AND (s.starts_at IS NULL OR s.starts_at<=now())
           AND (s.ends_at IS NULL OR s.ends_at>now())
           AND (s.inventory_id IS NULL OR i.is_active=true)
         ORDER BY s.code FOR UPDATE OF s`,
        [config.current_version_id],
      );
      const eligible=segmentResult.rows.filter((row:any)=>row.available);
      const totalWeight=eligible.reduce((sum:number,row:any)=>sum+Number(row.probability_bps),0);
      if(totalWeight<=0){await client.query('ROLLBACK');return c.json({error:'no_available_prizes'},409);}
      let draw=randomInt(totalWeight);
      let selected:any=null;
      for(const row of eligible){draw-=Number(row.probability_bps);if(draw<0){selected=row;break;}}
      if(!selected)selected=eligible[eligible.length-1];
      if(selected.inventory_id){
        const inv=await client.query(
          'SELECT stock_total,stock_remaining,is_active FROM public.wheel_prize_inventory WHERE id=$1::uuid FOR UPDATE',
          [selected.inventory_id],
        );
        if(inv.rowCount!==1||!inv.rows[0].is_active||
          (inv.rows[0].stock_total!==null&&Number(inv.rows[0].stock_remaining)<=0)){
          await client.query('ROLLBACK');return c.json({error:'prize_stock_changed_retry'},409);
        }
        if(inv.rows[0].stock_total!==null){
          await client.query(
            'UPDATE public.wheel_prize_inventory SET stock_remaining=stock_remaining-1,updated_at=now() WHERE id=$1::uuid',
            [selected.inventory_id],
          );
        }
      }

      const spinId=randomUUID();
      const tokenCost=freeSource==='tokens'?BigInt(String(config.token_cost)):0n;
      let costTxId:string|null=null;
      let prizeTxId:string|null=null;
      async function postLedger(unit:string,type:string,sourceType:string,sourceId:string,idempotency:string,
        debitAccount:string,creditAccount:string,amount:string,metadata:Record<string,unknown>){
        const tx=await client.query(
          `INSERT INTO public.ledger_transactions
           (unit_code,transaction_type,source_type,source_id,idempotency_key,status,actor_customer_user_id,metadata)
           VALUES($1,$2,$3,$4,$5,'draft',$6::uuid,$7::jsonb) RETURNING id`,
          [unit,type,sourceType,sourceId,idempotency,userId,JSON.stringify(metadata)],
        );
        await client.query(
          `INSERT INTO public.ledger_entries(transaction_id,account_id,unit_code,side,amount)
           VALUES($1::uuid,$2::uuid,$3,'debit',$5::bigint),($1::uuid,$4::uuid,$3,'credit',$5::bigint)`,
          [tx.rows[0].id,debitAccount,unit,creditAccount,amount],
        );
        await client.query("UPDATE public.ledger_transactions SET status='posted',posted_at=now() WHERE id=$1::uuid",[tx.rows[0].id]);
        return tx.rows[0].id as string;
      }

      if(freeSource==='tokens'){
        costTxId=await postLedger('TOKENS','wheel_spin_cost','wheel_spin_cost',spinId,
          `wheel:${spinId}:cost`,userTokenAccount.id,reserveTokenAccount.id,String(tokenCost),{wheelVersion:config.current_version_id});
      }

      const prizeType=String(selected.prize_type);
      const prizeValue=BigInt(String(selected.prize_value));
      let prizeName=String(selected.label);
      if(prizeType==='TOKENS'||prizeType==='POINTS'||prizeType==='WALLET_CREDIT'){
        const unit=prizeType==='TOKENS'?'TOKENS':prizeType==='POINTS'?'POINTS':'WALLET';
        await client.query(
          `INSERT INTO public.ledger_accounts(owner_user_id,unit_code,account_kind)
           VALUES($1::uuid,$2,'user')
           ON CONFLICT(owner_user_id,unit_code) WHERE owner_user_id IS NOT NULL DO NOTHING`,
          [userId,unit],
        );
        const userAccount=await client.query(
          'SELECT id FROM public.ledger_accounts WHERE owner_user_id=$1::uuid AND unit_code=$2 AND account_kind=\'user\' FOR UPDATE',
          [userId,unit],
        );
        const systemCode=unit==='TOKENS'?'tokens_issuance':unit==='POINTS'?'points_issuance':'platform_reserve';
        const system=await client.query(
          'SELECT id FROM public.ledger_accounts WHERE account_code=$1 AND unit_code=$2 AND account_kind=\'system\' FOR UPDATE',
          [systemCode,unit],
        );
        if(!userAccount.rows[0]||!system.rows[0])throw new Error('prize_ledger_accounts_missing');
        prizeTxId=await postLedger(unit,`wheel_prize_${unit.toLowerCase()}`,'wheel_spin_prize',
          `${spinId}:${unit.toLowerCase()}`,`wheel:${spinId}:prize:${unit}`,
          system.rows[0].id,userAccount.rows[0].id,String(prizeValue),{segmentId:selected.id,label:prizeName});
      }

      const snapshot={
        segmentId:selected.id,code:selected.code,label:prizeName,prizeType,
        prizeValue:prizeValue.toString(),configuredProbabilityBps:Number(selected.probability_bps),
        effectiveProbability:Number(selected.probability_bps)/totalWeight,
      };
      await client.query(
        `INSERT INTO public.wheel_spins
         (id,user_id,version_id,segment_id,free_spin_source,token_cost,result_snapshot,idempotency_key,
          cost_ledger_transaction_id,prize_ledger_transaction_id)
         VALUES($1::uuid,$2::uuid,$3::uuid,$4::uuid,$5,$6::bigint,$7::jsonb,$8,$9::uuid,$10::uuid)`,
        [spinId,userId,config.current_version_id,selected.id,freeSource,tokenCost.toString(),
          JSON.stringify(snapshot),key,costTxId,prizeTxId],
      );
      if(freeGrantId){
        await client.query(
          'UPDATE public.user_free_spins SET consumed_at=now(),spin_id=$2::uuid WHERE id=$1::uuid',
          [freeGrantId,spinId],
        );
      }

      let claim:any=null;
      if(['CASH_REWARD','PHYSICAL','COUPON','SUBSCRIPTION'].includes(prizeType)){
        const claimCode=randomBytes(8).toString('hex').toUpperCase();
        const claimResult=await client.query(
          `INSERT INTO public.wheel_prize_claims
           (spin_id,user_id,prize_type,prize_name,prize_value,inventory_id,claim_code)
           VALUES($1::uuid,$2::uuid,$3,$4,$5::bigint,$6::uuid,$7)
           RETURNING id,status,claim_code`,
          [spinId,userId,prizeType,prizeName,prizeValue.toString(),selected.inventory_id,claimCode],
        );
        claim=claimResult.rows[0];
      }else if(prizeType==='FREE_SPIN'){
        await client.query(
          `INSERT INTO public.user_free_spins(user_id,source_type,source_id)
           VALUES($1::uuid,'prize',$2)`,
          [userId,spinId],
        );
      }
      await client.query(
        `INSERT INTO public.audit_logs(actor_customer_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'wheel.spin','wheel_spin',$2,$3::jsonb)`,
        [userId,spinId,JSON.stringify({freeSpinSource:freeSource,tokenCost:tokenCost.toString(),result:snapshot})],
      );
      await client.query('COMMIT');
      return c.json({success:true,spin:{id:spinId,result:snapshot,freeSpinSource:freeSource,
        tokenCost:tokenCost.toString(),claim}});
    }catch(error){
      await client.query('ROLLBACK').catch(()=>undefined);
      if((error as {code?:string})?.code==='23505'){
        const replay=await pool.query(
          'SELECT id,result_snapshot,free_spin_source,token_cost::text,created_at FROM public.wheel_spins WHERE user_id=$1::uuid AND idempotency_key=$2',
          [userId,key],
        );
        if(replay.rowCount===1)return c.json({success:true,spin:replay.rows[0],replayed:true});
      }
      console.error('Wheel spin failed',error);
      return c.json({error:'wheel_spin_failed'},500);
    }finally{client.release();}
  });

  routes.get('/api/v1/prizes/claims',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    const result=await pool.query(
      `SELECT id,prize_type,prize_name,prize_value::text,status,claim_code,admin_note,
              delivery_reference,created_at,delivered_at
       FROM public.wheel_prize_claims WHERE user_id=$1::uuid ORDER BY created_at DESC LIMIT 50`,
      [userId],
    );
    return c.json({claims:result.rows});
  });

  routes.get('/api/v1/admin/referrals',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'referrals.manage'))return c.json({error:'forbidden'},403);
    const [settings,rows,summary]=await Promise.all([
      pool.query('SELECT enabled,referrer_tokens::text,referred_tokens::text,referrer_free_spins,referred_free_spins,updated_at FROM public.referral_reward_settings WHERE id=1'),
      pool.query(
        `SELECT r.id,r.status,r.referral_code,r.created_at,r.qualified_at,r.review_note,
                a.phone_e164 AS referrer_phone,ap.display_name AS referrer_name,
                b.phone_e164 AS referred_phone,bp.display_name AS referred_name
         FROM public.referrals r
         JOIN public.app_users a ON a.id=r.referrer_user_id
         JOIN public.app_users b ON b.id=r.referred_user_id
         LEFT JOIN public.user_profiles ap ON ap.user_id=a.id
         LEFT JOIN public.user_profiles bp ON bp.user_id=b.id
         ORDER BY CASE WHEN r.status='pending' THEN 0 ELSE 1 END,r.created_at DESC LIMIT 300`,
      ),
      pool.query(`SELECT count(*)::text AS total,count(*) FILTER(WHERE status='pending')::text AS pending,
        count(*) FILTER(WHERE status='qualified')::text AS qualified,
        count(*) FILTER(WHERE status='rejected')::text AS rejected FROM public.referrals`),
    ]);
    return c.json({settings:settings.rows[0]??null,referrals:rows.rows,summary:summary.rows[0]??null});
  });

  routes.put('/api/v1/admin/referrals/settings',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'referrals.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as any;
    const validWhole=(v:any,max=9007199254740991)=>Number.isSafeInteger(Number(v))&&Number(v)>=0&&Number(v)<=max;
    if(typeof body?.enabled!=='boolean'||!validWhole(body.referrerTokens)||!validWhole(body.referredTokens)||
       !validWhole(body.referrerFreeSpins,100)||!validWhole(body.referredFreeSpins,100)){
      return c.json({error:'validation_error'},400);
    }
    const result=await pool.query(
      `UPDATE public.referral_reward_settings
       SET enabled=$1,referrer_tokens=$2::bigint,referred_tokens=$3::bigint,
           referrer_free_spins=$4,referred_free_spins=$5,updated_by=$6::uuid,updated_at=now()
       WHERE id=1
       RETURNING enabled,referrer_tokens::text,referred_tokens::text,referrer_free_spins,referred_free_spins,updated_at`,
      [body.enabled,String(body.referrerTokens),String(body.referredTokens),Number(body.referrerFreeSpins),Number(body.referredFreeSpins),actor],
    );
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'referrals.settings_updated','referral_reward_settings','1',$2::jsonb)`,
      [actor,JSON.stringify(result.rows[0])],
    );
    return c.json({settings:result.rows[0]});
  });

  routes.post('/api/v1/admin/referrals/:id/review',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'referrals.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>({})) as {action?:unknown;note?:unknown};
    if(!['approve','reject'].includes(String(body?.action))||
       (body?.note!==undefined&&(typeof body.note!=='string'||body.note.length>500))||
       !/^[0-9a-f-]{36}$/i.test(c.req.param('id')))return c.json({error:'validation_error'},400);
    const client=await pool.connect();
    try{
      await client.query('BEGIN');
      const found=await client.query('SELECT * FROM public.referrals WHERE id=$1::uuid FOR UPDATE',[c.req.param('id')]);
      if(found.rowCount!==1){await client.query('ROLLBACK');return c.json({error:'referral_not_found'},404);}
      const referral=found.rows[0];
      if(referral.status!=='pending'){await client.query('ROLLBACK');return c.json({error:'referral_already_reviewed'},409);}
      if(body?.action==='reject'){
        await client.query(
          `UPDATE public.referrals SET status='rejected',reviewed_by=$2::uuid,review_note=$3 WHERE id=$1::uuid`,
          [referral.id,actor,body.note??null],
        );
        await client.query(
          `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
           VALUES($1::uuid,'referrals.rejected','referral',$2,$3::jsonb)`,
          [actor,referral.id,JSON.stringify({referrerUserId:referral.referrer_user_id,referredUserId:referral.referred_user_id,note:body.note??null})],
        );
        await client.query('COMMIT');
        return c.json({success:true,status:'rejected'});
      }
      const participants=await client.query(
        `SELECT id,status,profile_completed FROM public.app_users
         WHERE id=ANY($1::uuid[]) FOR UPDATE`,
        [[referral.referrer_user_id,referral.referred_user_id]],
      );
      if(participants.rowCount!==2||participants.rows.some((user:any)=>user.status!=='active'||user.profile_completed!==true)){
        await client.query('ROLLBACK');
        return c.json({error:'referral_users_not_eligible'},409);
      }
      const settingsResult=await client.query('SELECT * FROM public.referral_reward_settings WHERE id=1 FOR UPDATE');
      const settings=settingsResult.rows[0];
      if(!settings?.enabled){await client.query('ROLLBACK');return c.json({error:'referral_rewards_disabled'},409);}
      const tokenIssuer=await client.query(
        `SELECT id FROM public.ledger_accounts WHERE unit_code='TOKENS' AND account_kind='system' AND account_code='tokens_issuance' FOR UPDATE`,
      );
      const recipients=[
        {userId:referral.referrer_user_id,tokens:BigInt(String(settings.referrer_tokens)),spins:Number(settings.referrer_free_spins)},
        {userId:referral.referred_user_id,tokens:BigInt(String(settings.referred_tokens)),spins:Number(settings.referred_free_spins)},
      ];
      for(const recipient of recipients){
        if(recipient.tokens>0n){
          if(!tokenIssuer.rows[0])throw new Error('token_issuance_account_missing');
          await client.query(
            `INSERT INTO public.ledger_accounts(owner_user_id,unit_code,account_kind)
             VALUES($1::uuid,'TOKENS','user')
             ON CONFLICT(owner_user_id,unit_code) WHERE owner_user_id IS NOT NULL DO NOTHING`,
            [recipient.userId],
          );
          const userAccount=await client.query(
            `SELECT id FROM public.ledger_accounts WHERE owner_user_id=$1::uuid AND unit_code='TOKENS' AND account_kind='user' FOR UPDATE`,
            [recipient.userId],
          );
          const tx=await client.query(
            `INSERT INTO public.ledger_transactions
             (unit_code,transaction_type,source_type,source_id,idempotency_key,status,actor_user_id,metadata)
             VALUES('TOKENS','referral_reward','referral',$1,$2,'draft',$3::uuid,$4::jsonb) RETURNING id`,
            [referral.id,`referral:${referral.id}:${recipient.userId}:tokens`,actor,
             JSON.stringify({referralId:referral.id,recipientUserId:recipient.userId,amount:recipient.tokens.toString()})],
          );
          await client.query(
            `INSERT INTO public.ledger_entries(transaction_id,account_id,unit_code,side,amount)
             VALUES($1::uuid,$2::uuid,'TOKENS','debit',$4::bigint),($1::uuid,$3::uuid,'TOKENS','credit',$4::bigint)`,
            [tx.rows[0].id,tokenIssuer.rows[0].id,userAccount.rows[0].id,recipient.tokens.toString()],
          );
          await client.query("UPDATE public.ledger_transactions SET status='posted',posted_at=now() WHERE id=$1::uuid",[tx.rows[0].id]);
          await client.query(
            `INSERT INTO public.referral_reward_records(referral_id,user_id,reward_type,amount,ledger_transaction_id)
             VALUES($1::uuid,$2::uuid,'TOKENS',$3::bigint,$4::uuid)`,
            [referral.id,recipient.userId,recipient.tokens.toString(),tx.rows[0].id],
          );
        }
        if(recipient.spins>0){
          let firstSpinId:string|null=null;
          for(let index=1;index<=recipient.spins;index++){
            const grant=await client.query(
              `INSERT INTO public.user_free_spins(user_id,source_type,source_id,granted_by)
               VALUES($1::uuid,'referral',$2,$3::uuid) RETURNING id`,
              [recipient.userId,`${referral.id}:${recipient.userId}:${index}`,actor],
            );
            if(index===1)firstSpinId=grant.rows[0].id as string;
          }
          await client.query(
            `INSERT INTO public.referral_reward_records(referral_id,user_id,reward_type,amount,free_spin_id)
             VALUES($1::uuid,$2::uuid,'FREE_SPIN',$3::bigint,$4::uuid)`,
            [referral.id,recipient.userId,String(recipient.spins),firstSpinId],
          );
        }
      }
      await client.query(
        `UPDATE public.referrals SET status='qualified',qualified_at=now(),reviewed_by=$2::uuid,review_note=$3
         WHERE id=$1::uuid`,
        [referral.id,actor,body.note??null],
      );
      await client.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'referrals.qualified','referral',$2,$3::jsonb)`,
        [actor,referral.id,JSON.stringify({rewards:recipients.map(x=>({userId:x.userId,tokens:x.tokens.toString(),freeSpins:x.spins})),note:body.note??null})],
      );
      await client.query('COMMIT');
      return c.json({success:true,status:'qualified',rewards:recipients.map(x=>({userId:x.userId,tokens:x.tokens.toString(),freeSpins:x.spins}))});
    }catch(error){
      await client.query('ROLLBACK').catch(()=>undefined);
      console.error('Referral review failed',error);
      return c.json({error:'referral_review_failed'},500);
    }finally{client.release();}
  });

  routes.get('/api/v1/admin/wheel',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'wheel.read'))return c.json({error:'forbidden'},403);
    const [config,inventory,claims]=await Promise.all([
      pool.query(
        `SELECT c.*,v.version_number FROM public.wheel_configs c
         LEFT JOIN public.wheel_probability_versions v ON v.id=c.current_version_id WHERE c.id=1`,
      ),
      pool.query('SELECT * FROM public.wheel_prize_inventory ORDER BY created_at DESC LIMIT 200'),
      pool.query(`SELECT status,count(*)::text AS count FROM public.wheel_prize_claims GROUP BY status`),
    ]);
    let segments=[];
    const versionId=config.rows[0]?.current_version_id;
    if(versionId){
      const rows=await pool.query(
        `SELECT s.*,i.title AS inventory_title,i.stock_total,i.stock_remaining
         FROM public.wheel_segments s LEFT JOIN public.wheel_prize_inventory i ON i.id=s.inventory_id
         WHERE s.version_id=$1::uuid ORDER BY s.code`,[versionId],
      );
      segments=rows.rows;
    }
    return c.json({config:config.rows[0]??null,inventory:inventory.rows,claimsSummary:claims.rows,segments});
  });

  routes.get('/api/v1/admin/wheel/versions',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'wheel.read'))return c.json({error:'forbidden'},403);
    const result=await pool.query(
      `SELECT v.id,v.version_number,v.status,v.notes,v.created_at,v.activated_at,
              COALESCE(SUM(s.probability_bps) FILTER(WHERE s.is_active),0)::int AS total_probability_bps,
              COUNT(s.id) FILTER(WHERE s.is_active)::int AS active_segments
       FROM public.wheel_probability_versions v LEFT JOIN public.wheel_segments s ON s.version_id=v.id
       GROUP BY v.id ORDER BY v.version_number DESC LIMIT 50`,
    );
    return c.json({versions:result.rows});
  });

  routes.post('/api/v1/admin/wheel/inventory',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'prizes.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as any;
    const code=typeof body?.code==='string'?body.code.trim():'';
    const title=typeof body?.title==='string'?body.title.trim():'';
    const category=body?.category;
    const total=body?.stockTotal===null||body?.stockTotal===undefined?null:Number(body.stockTotal);
    const remaining=body?.stockRemaining===undefined?(total??0):Number(body.stockRemaining);
    const cost=Number(body?.unitCostSyp??0),estimated=Number(body?.estimatedValueSyp??0);
    const funding=body?.fundingSource??'admin';
    if(!/^[a-z0-9_-]{2,60}$/.test(code)||!title||title.length>160||
       !['physical','coupon','other'].includes(String(category))||
       (total!==null&&(!Number.isSafeInteger(total)||total<0))||
       !Number.isSafeInteger(remaining)||remaining<0||(total!==null&&remaining>total)||
       !Number.isSafeInteger(cost)||cost<0||!Number.isSafeInteger(estimated)||estimated<0||
       !['admin','sponsor','shared'].includes(String(funding))||
       (funding==='sponsor'&&(typeof body?.sponsorName!=='string'||!body.sponsorName.trim()))) {
      return c.json({error:'validation_error'},400);
    }
    try{
      const result=await pool.query(
        `INSERT INTO public.wheel_prize_inventory
         (code,title,category,estimated_value_syp,unit_cost_syp,stock_total,stock_remaining,
          funding_source,sponsor_name,image_url)
         VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) RETURNING *`,
        [code,title,category,estimated,cost,total,remaining,funding,body.sponsorName??null,body.imageUrl??null],
      );
      await pool.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'wheel.inventory_created','wheel_prize_inventory',$2,$3::jsonb)`,
        [actor,result.rows[0].id,JSON.stringify({code,title,stockTotal:total,stockRemaining:remaining,funding})],
      );
      return c.json({inventory:result.rows[0]},201);
    }catch(error){
      if((error as {code?:string})?.code==='23505')return c.json({error:'inventory_code_exists'},409);
      console.error('Wheel inventory create failed',error);
      return c.json({error:'inventory_create_failed'},500);
    }
  });

  routes.post('/api/v1/admin/wheel/versions',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'wheel.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as any;
    const segments=body?.segments;
    const allowed=['TOKENS','POINTS','WALLET_CREDIT','CASH_REWARD','PHYSICAL','COUPON','SUBSCRIPTION','FREE_SPIN','NO_PRIZE'];
    if(!Array.isArray(segments)||segments.length<2||segments.length>32||
       segments.some((s:any)=>!s||typeof s.code!=='string'||!/^[a-z0-9_-]{2,60}$/.test(s.code)||
         typeof s.label!=='string'||!s.label.trim()||s.label.length>120||
         !allowed.includes(String(s.prizeType))||
         !Number.isSafeInteger(Number(s.prizeValue))||Number(s.prizeValue)<0||
         !Number.isInteger(Number(s.probabilityBps))||Number(s.probabilityBps)<0||Number(s.probabilityBps)>10000||
         typeof s.isActive!=='boolean'||
         (s.prizeType==='PHYSICAL'&&typeof s.inventoryId!=='string')||
         (s.prizeType==='NO_PRIZE'&&Number(s.prizeValue)!==0)||
         (s.prizeType!=='NO_PRIZE'&&Number(s.prizeValue)<=0)||
         (s.startsAt!==undefined&&s.startsAt!==null&&s.startsAt!==''&&!Number.isFinite(Date.parse(String(s.startsAt))))||
         (s.endsAt!==undefined&&s.endsAt!==null&&s.endsAt!==''&&!Number.isFinite(Date.parse(String(s.endsAt))))||
         (s.startsAt&&s.endsAt&&Date.parse(String(s.endsAt))<=Date.parse(String(s.startsAt))))||
       segments.reduce((sum:number,s:any)=>sum+Number(s.probabilityBps),0)!==10000||
        (body?.publish===true&&(body?.enabled!==true||!Number.isSafeInteger(Number(body?.tokenCost))||Number(body.tokenCost)<0||
          !Number.isInteger(Number(body?.dailyFreeSpins))||Number(body.dailyFreeSpins)<0||Number(body.dailyFreeSpins)>100))){
      return c.json({error:'invalid_probability_distribution_or_segments'},400);
    }
    const client=await pool.connect();
    try{
      await client.query('BEGIN');
      await client.query("SELECT pg_advisory_xact_lock(hashtext('halawin:wheel-version'))");
      const next=await client.query('SELECT COALESCE(MAX(version_number),0)+1 AS version FROM public.wheel_probability_versions');
      const version=await client.query(
        `INSERT INTO public.wheel_probability_versions(version_number,status,notes,created_by)
         VALUES($1,'draft',$2,$3::uuid) RETURNING id,version_number`,
        [next.rows[0].version,typeof body.notes==='string'?body.notes:null,actor],
      );
      for(const segment of segments){
        if(segment.prizeType==='PHYSICAL'){
          const inv=await client.query('SELECT id FROM public.wheel_prize_inventory WHERE id=$1::uuid AND is_active=true',[segment.inventoryId]);
          if(inv.rowCount!==1)throw new Error('invalid_prize_inventory');
        }
        await client.query(
          `INSERT INTO public.wheel_segments
           (version_id,code,label,prize_type,prize_value,probability_bps,inventory_id,image_url,is_active,starts_at,ends_at)
           VALUES($1::uuid,$2,$3,$4,$5::bigint,$6,$7::uuid,$8,$9,$10::timestamptz,$11::timestamptz)`,
          [version.rows[0].id,segment.code,segment.label.trim(),segment.prizeType,String(segment.prizeValue),
            Number(segment.probabilityBps),segment.inventoryId??null,segment.imageUrl??null,segment.isActive,
            segment.startsAt||null,segment.endsAt||null],
        );
      }
      if(body.publish===true){
        await client.query(
          `UPDATE public.wheel_probability_versions SET status='archived'
           WHERE status='current' AND id<>$1::uuid`,[version.rows[0].id],
        );
        await client.query(
          `UPDATE public.wheel_probability_versions SET status='current',activated_at=now()
           WHERE id=$1::uuid`,[version.rows[0].id],
        );
        const activated=await client.query(
          `UPDATE public.wheel_configs SET enabled=true,token_cost=$1::bigint,daily_free_spins=$2,
           current_version_id=$3::uuid,updated_by=$4::uuid,updated_at=now()
           WHERE id=1 RETURNING id`,
          [Number(body.tokenCost),Number(body.dailyFreeSpins),version.rows[0].id,actor],
        );
        if(activated.rowCount!==1)throw new Error('wheel_config_missing');
      }
      await client.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,$2,'wheel_probability_version',$3,$4::jsonb)`,
        [actor,body.publish===true?'wheel.probability_version_published':'wheel.probability_version_created',
          version.rows[0].id,JSON.stringify({version:Number(version.rows[0].version_number),segments:segments.length,totalProbabilityBps:10000,published:body.publish===true})],
      );
      await client.query('COMMIT');
      return c.json({version:version.rows[0],published:body.publish===true},201);
    }catch(error){
      await client.query('ROLLBACK').catch(()=>undefined);
      console.error('Wheel version create failed',error);
      return c.json({error:'wheel_version_create_failed'},400);
    }finally{client.release();}
  });

  routes.put('/api/v1/admin/wheel/settings',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'wheel.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as any;
    const enabled=body?.enabled;
    const tokenCost=Number(body?.tokenCost);
    const daily=Number(body?.dailyFreeSpins);
    const versionId=body?.currentVersionId===null?null:body?.currentVersionId;
    if(typeof enabled!=='boolean'||!Number.isSafeInteger(tokenCost)||tokenCost<0||
       !Number.isInteger(daily)||daily<0||daily>100||
       (versionId!==null&&(typeof versionId!=='string'||!/^[0-9a-f-]{36}$/i.test(versionId)))||
       (enabled&&!versionId))return c.json({error:'validation_error'},400);
    const client=await pool.connect();
    try{
      await client.query('BEGIN');
      if(versionId){
        const version=await client.query(
          'SELECT id FROM public.wheel_probability_versions WHERE id=$1::uuid FOR UPDATE',[versionId],
        );
        const distribution=await client.query(
          `SELECT COALESCE(SUM(probability_bps) FILTER(WHERE is_active),0)::int AS total,
                  COUNT(*) FILTER(WHERE is_active)::int AS segments
           FROM public.wheel_segments WHERE version_id=$1::uuid`,[versionId],
        );
        if(version.rowCount!==1||distribution.rows[0].total!==10000||distribution.rows[0].segments<2){
          await client.query('ROLLBACK');return c.json({error:'probabilities_must_total_10000'},400);
        }
        await client.query(
          `UPDATE public.wheel_probability_versions SET status='archived'
           WHERE status='current' AND id<>$1::uuid`,[versionId],
        );
        await client.query(
          `UPDATE public.wheel_probability_versions SET status='current',activated_at=COALESCE(activated_at,now())
           WHERE id=$1::uuid`,[versionId],
        );
      }
      const result=await client.query(
        `UPDATE public.wheel_configs SET enabled=$1,token_cost=$2::bigint,daily_free_spins=$3,
         current_version_id=$4::uuid,updated_by=$5::uuid,updated_at=now()
         WHERE id=1 RETURNING *`,
        [enabled,tokenCost,daily,versionId,actor],
      );
      await client.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'wheel.settings_updated','wheel_config','1',$2::jsonb)`,
        [actor,JSON.stringify({enabled,tokenCost,dailyFreeSpins:daily,currentVersionId:versionId})],
      );
      await client.query('COMMIT');
      return c.json({config:result.rows[0]});
    }catch(error){
      await client.query('ROLLBACK').catch(()=>undefined);
      console.error('Wheel settings update failed',error);
      return c.json({error:'wheel_settings_update_failed'},500);
    }finally{client.release();}
  });

  routes.get('/api/v1/admin/prize-claims',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'prizes.manage'))return c.json({error:'forbidden'},403);
    const status=c.req.query('status')||null;
    const result=await pool.query(
      `SELECT c.*,u.phone_e164,p.display_name,i.title AS inventory_title
       FROM public.wheel_prize_claims c JOIN public.app_users u ON u.id=c.user_id
       LEFT JOIN public.user_profiles p ON p.user_id=u.id
       LEFT JOIN public.wheel_prize_inventory i ON i.id=c.inventory_id
       WHERE ($1::text IS NULL OR c.status=$1)
       ORDER BY CASE WHEN c.status='pending_review' THEN 0 ELSE 1 END,c.created_at DESC LIMIT 200`,
      [status],
    );
    return c.json({claims:result.rows});
  });

  routes.post('/api/v1/admin/prize-claims/:id/review',async(c)=>{
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'prizes.manage'))return c.json({error:'forbidden'},403);
    if(!/^[0-9a-f-]{36}$/i.test(c.req.param('id')))return c.json({error:'validation_error'},400);
    const body=await c.req.json().catch(()=>({})) as {action?:unknown;note?:unknown;deliveryReference?:unknown};
    if(!['approve','ready','deliver','cancel'].includes(String(body?.action))||
       (body?.note!==undefined&&(typeof body.note!=='string'||body.note.length>500))||
       (body?.action==='deliver'&&(typeof body.deliveryReference!=='string'||body.deliveryReference.trim().length<3))){
      return c.json({error:'validation_error'},400);
    }
    const client=await pool.connect();
    try{
      await client.query('BEGIN');
      const found=await client.query('SELECT * FROM public.wheel_prize_claims WHERE id=$1::uuid FOR UPDATE',[c.req.param('id')]);
      if(found.rowCount!==1){await client.query('ROLLBACK');return c.json({error:'claim_not_found'},404);}
      const claim=found.rows[0];
      const next=body.action==='approve'?'approved':body.action==='ready'?'ready_for_delivery':body.action==='deliver'?'delivered':'cancelled';
      const allowed:Record<string,string[]>={pending_review:['approved','cancelled'],approved:['ready_for_delivery','cancelled'],ready_for_delivery:['delivered','cancelled']};
      if(!allowed[claim.status]?.includes(next)){await client.query('ROLLBACK');return c.json({error:'invalid_claim_transition'},409);}
      if(next==='cancelled'&&claim.inventory_id){
        await client.query(
          `UPDATE public.wheel_prize_inventory SET stock_remaining=stock_remaining+1,updated_at=now()
           WHERE id=$1::uuid AND stock_total IS NOT NULL`,[claim.inventory_id],
        );
      }
      await client.query(
        `UPDATE public.wheel_prize_claims SET status=$2,admin_note=COALESCE($3,admin_note),
         delivery_reference=COALESCE($4,delivery_reference),reviewed_by=$5::uuid,
         reviewed_at=COALESCE(reviewed_at,now()),delivered_at=CASE WHEN $2='delivered' THEN now() ELSE delivered_at END,
         updated_at=now() WHERE id=$1::uuid`,
        [claim.id,next,body.note??null,body.deliveryReference??null,actor],
      );
      await client.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'wheel.prize_claim_status_changed','wheel_prize_claim',$2,$3::jsonb)`,
        [actor,claim.id,JSON.stringify({from:claim.status,to:next,deliveryReference:body.deliveryReference??null})],
      );
      await client.query('COMMIT');
      return c.json({success:true,status:next});
    }catch(error){
      await client.query('ROLLBACK').catch(()=>undefined);
      console.error('Prize claim review failed',error);
      return c.json({error:'claim_review_failed'},500);
    }finally{client.release();}
  });


  // Live room and radio administration.
  routes.get('/api/v1/admin/notifications', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'content.manage')) return c.json({ error: 'forbidden' }, 403);
    const result = await pool.query(
      `SELECT n.id,n.notification_type,n.title,n.body,n.created_at,n.read_at,
              p.display_name,p.public_id
       FROM public.user_notifications n
       LEFT JOIN public.user_profiles p ON p.user_id=n.user_id
       ORDER BY n.created_at DESC LIMIT 100`,
    );
    return c.json({ notifications: result.rows });
  });

  routes.post('/api/v1/admin/notifications', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'content.manage')) return c.json({ error: 'forbidden' }, 403);
    const body = await c.req.json().catch(() => null) as any;
    const title = typeof body?.title === 'string' ? body.title.trim() : '';
    const message = typeof body?.body === 'string' ? body.body.trim() : '';
    const audience = body?.audience === 'user' ? 'user' : body?.audience === 'all' ? 'all' : '';
    const publicId = typeof body?.publicId === 'string' ? body.publicId.trim() : '';
    const notificationType = typeof body?.notificationType === 'string' ? body.notificationType.trim() : 'announcement';
    if (!title || title.length > 160 || message.length > 1000 || !audience ||
        notificationType.length < 2 || notificationType.length > 60 ||
        (audience === 'user' && !publicId)) {
      return c.json({ error: 'validation_error' }, 400);
    }
    const payload = body?.payload && typeof body.payload === 'object' && !Array.isArray(body.payload)
      ? JSON.stringify(body.payload) : '{}';
    if (audience === 'user') {
      const target = await pool.query('SELECT user_id FROM public.user_profiles WHERE public_id=$1 LIMIT 1', [publicId]);
      if (!target.rows[0]) return c.json({ error: 'user_not_found' }, 404);
      const inserted = await pool.query(
        `INSERT INTO public.user_notifications(user_id,notification_type,title,body,payload)
         VALUES($1::uuid,$2,$3,$4,$5::jsonb) RETURNING id`,
        [target.rows[0].user_id,notificationType,title,message,payload],
      );
      await pool.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'notification.sent','user_notification',$2,$3::jsonb)`,
        [actor,inserted.rows[0].id,JSON.stringify({audience,publicId,notificationType})],
      );
      return c.json({ success: true, sentCount: 1 }, 201);
    }
    const inserted = await pool.query(
      `INSERT INTO public.user_notifications(user_id,notification_type,title,body,payload)
       SELECT p.user_id,$1,$2,$3,$4::jsonb FROM public.user_profiles p
       RETURNING id`,
      [notificationType,title,message,payload],
    );
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'notification.broadcast','user_notifications','all',$2::jsonb)`,
      [actor,JSON.stringify({sentCount:inserted.rowCount??0,notificationType})],
    );
    return c.json({ success: true, sentCount: inserted.rowCount ?? 0 }, 201);
  });

  routes.get('/api/v1/admin/live-room', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'rooms.manage')) return c.json({ error: 'forbidden' }, 403);
    const result = await pool.query(
      `SELECT code,title,description,status,admin_only_publish,allow_comments,
              allow_reactions,allow_gifts,stream_url,scheduled_at,started_at,ended_at,question_enabled,question_text,
              audio_delivery_provider,audio_publisher_session_id,audio_track_name,audio_publisher_mid,audio_published_at
       FROM public.live_rooms WHERE code='main' LIMIT 1`,
    );
    return c.json({ room: result.rows[0] ?? null });
  });


  routes.get('/api/v1/admin/live-room/audio/ice-servers', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'rooms.manage')) return c.json({ error: 'forbidden' }, 403);
    return c.json(await cloudflareTurnIceServers('halawin-admin'));
  });

  routes.post('/api/v1/admin/live-room/audio/publish', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'rooms.manage')) return c.json({ error: 'forbidden' }, 403);
    const body = await c.req.json().catch(() => null) as any;
    const sdp = body?.sessionDescription?.sdp;
    const type = body?.sessionDescription?.type;
    const mid = typeof body?.mid === 'string' ? body.mid.trim() : '';
    if (type !== 'offer' || typeof sdp !== 'string' || sdp.length < 20 || sdp.length > 200000 ||
        !/^[A-Za-z0-9_-]{1,32}$/.test(mid)) {
      return c.json({ error: 'invalid_sfu_offer' }, 400);
    }
    const room = await pool.query(
      `SELECT id,status,admin_only_publish,audio_publisher_session_id
       FROM public.live_rooms WHERE code='main' LIMIT 1`,
    );
    if (!room.rows[0] || room.rows[0].status !== 'live' || room.rows[0].admin_only_publish !== true) {
      return c.json({ error: 'live_room_not_ready' }, 409);
    }
    if (room.rows[0].audio_publisher_session_id) {
      return c.json({ error: 'audio_publisher_already_active' }, 409);
    }
    let appId: string;
    let appSecret: string;
    try {
      ({ appId, appSecret } = cloudflareRealtimeCredentials());
    } catch {
      return c.json({ error: 'audio_service_not_configured' }, 503);
    }
    try {
      const created = await cloudflareRealtimeRequest(appId, appSecret, '/sessions/new', 'POST');
      const sessionId = typeof created.sessionId === 'string' ? created.sessionId : '';
      if (!sessionId) throw new Error('cloudflare_sfu_session_missing');
      const published = await cloudflareRealtimeRequest(
        appId, appSecret, `/sessions/${encodeURIComponent(sessionId)}/tracks/new`, 'POST', {
          sessionDescription: { type: 'offer', sdp },
          tracks: [{ location: 'local', mid, trackName: 'halawin-audio' }],
        },
      );
      const trackResult = Array.isArray(published.tracks) ? published.tracks[0] : null;
      const answer = published.sessionDescription;
      if (!trackResult || trackResult.errorCode || trackResult.error ||
          !answer || answer.type !== 'answer' || typeof answer.sdp !== 'string') {
        throw new Error('cloudflare_sfu_publish_rejected');
      }
      const saved = await pool.query(
        `UPDATE public.live_rooms
         SET audio_delivery_provider='cloudflare_realtime_sfu',
             audio_publisher_session_id=$2,
             audio_track_name='halawin-audio',
             audio_publisher_mid=$3,
             audio_published_at=now(),
             updated_at=now()
         WHERE id=$1::uuid AND status='live' AND audio_publisher_session_id IS NULL
         RETURNING code`,
        [room.rows[0].id, sessionId, mid],
      );
      if (!saved.rowCount) {
        await closeCloudflarePublisher(appId, appSecret, sessionId, mid).catch(() => undefined);
        return c.json({ error: 'audio_publisher_already_active' }, 409);
      }
      await pool.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'live_room.audio_published','live_room','main',$2::jsonb)`,
        [actor, JSON.stringify({ provider: 'cloudflare_realtime_sfu', trackName: 'halawin-audio' })],
      );
      return c.json({ sessionId, trackName: 'halawin-audio', sessionDescription: answer });
    } catch (error) {
      console.error('Cloudflare audio publish failed', error);
      return c.json({ error: error instanceof Error && error.message === 'cloudflare_sfu_not_configured'
        ? 'audio_service_not_configured' : 'audio_publish_failed' }, 502);
    }
  });

  routes.post('/api/v1/admin/live-room/audio/stop', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'rooms.manage')) return c.json({ error: 'forbidden' }, 403);
    const room = await pool.query(
      `SELECT id,audio_delivery_provider,audio_publisher_session_id,audio_publisher_mid
       FROM public.live_rooms WHERE code='main' LIMIT 1`,
    );
    if (!room.rows[0]) return c.json({ error: 'room_not_found' }, 404);
    const sessionId = room.rows[0].audio_publisher_session_id?.toString() ?? '';
    const mid = room.rows[0].audio_publisher_mid?.toString() ?? '';
    if (sessionId && mid && room.rows[0].audio_delivery_provider === 'cloudflare_realtime_sfu') {
      try {
        const { appId, appSecret } = cloudflareRealtimeCredentials();
        await closeCloudflarePublisher(appId, appSecret, sessionId, mid);
      } catch (error) {
        console.error('Cloudflare audio stop failed', error);
        return c.json({ error: 'audio_stop_failed' }, 502);
      }
    }
    await pool.query(
      `UPDATE public.live_rooms
       SET audio_delivery_provider='legacy_webrtc',audio_publisher_session_id=NULL,
           audio_track_name=NULL,audio_publisher_mid=NULL,audio_published_at=NULL,updated_at=now()
       WHERE id=$1::uuid`,
      [room.rows[0].id],
    );
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'live_room.audio_stopped','live_room','main','{}'::jsonb)`,
      [actor],
    );
    return c.json({ success: true });
  });

  routes.get('/api/v1/admin/live-room/activity', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'rooms.manage')) return c.json({ error: 'forbidden' }, 403);
    const room = await pool.query("SELECT id,status,started_at FROM public.live_rooms WHERE code='main' LIMIT 1");
    if (!room.rows[0] || room.rows[0].status !== 'live' || !room.rows[0].started_at) {
      return c.json({ roomLive: false, comments: [], gifts: [], reactions: [] });
    }
    const roomId = room.rows[0].id;
    const startedAt = room.rows[0].started_at;
    const afterRaw = c.req.query('after');
    if (afterRaw !== undefined && !Number.isFinite(Date.parse(afterRaw))) {
      return c.json({ error: 'validation_error' }, 400);
    }
    const since = afterRaw
      ? new Date(Math.max(Date.parse(afterRaw), Date.parse(String(startedAt)))).toISOString()
      : startedAt;
    const cursorResult = await pool.query('SELECT clock_timestamp() AS cursor');
    const nextCursor = cursorResult.rows[0].cursor;
    const [gifts,reactions] = await Promise.all([
      pool.query(
        `SELECT g.id,g.quantity,g.total_tokens::text,g.created_at,p.display_name,
                cat.title AS gift_title,cat.icon_key
         FROM public.live_room_gifts g
         JOIN public.gift_catalog cat ON cat.id=g.gift_id
         LEFT JOIN public.user_profiles p ON p.user_id=g.sender_user_id
         WHERE g.room_id=$1::uuid AND g.created_at >= $2::timestamptz
         ORDER BY g.created_at DESC LIMIT 1000`,
        [roomId,since],
      ),
      pool.query(
        `SELECT r.id,r.user_id,r.reaction_code,r.created_at,p.display_name,p.public_id
         FROM public.live_room_reactions r
         LEFT JOIN public.user_profiles p ON p.user_id=r.user_id
         WHERE r.room_id=$1::uuid AND r.created_at >= $2::timestamptz
         ORDER BY r.created_at DESC LIMIT 5000`,
        [roomId,since],
      ),
    ]);
    return c.json({roomLive:true,comments:[],gifts:gifts.rows,reactions:reactions.rows,nextCursor});
  });

  routes.get('/api/v1/admin/live-room/bans', async (c) => {
    if (!pool) return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'rooms.manage'))return c.json({error:'forbidden'},403);
    const room=await pool.query("SELECT id FROM public.live_rooms WHERE code='main' LIMIT 1");
    if(!room.rows[0])return c.json({error:'room_not_found'},404);
    const result=await pool.query(
      `SELECT b.user_id,b.reason,b.created_at,p.display_name,p.public_id
       FROM public.live_room_comment_bans b
       LEFT JOIN public.user_profiles p ON p.user_id=b.user_id
       WHERE b.room_id=$1::uuid AND b.revoked_at IS NULL
       ORDER BY b.created_at DESC LIMIT 200`,
      [room.rows[0].id],
    );
    return c.json({bans:result.rows});
  });

  routes.post('/api/v1/admin/live-room/users/:userId/ban', async (c) => {
    if (!pool) return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'rooms.manage'))return c.json({error:'forbidden'},403);
    const userId=c.req.param('userId');
    if(!/^[0-9a-f-]{36}$/i.test(userId))return c.json({error:'validation_error'},400);
    const body=await c.req.json().catch(()=>null) as any;
    const reason=typeof body?.reason==='string'?body.reason.trim():'';
    if(reason.length<3||reason.length>500)return c.json({error:'validation_error'},400);
    const room=await pool.query("SELECT id FROM public.live_rooms WHERE code='main' LIMIT 1");
    if(!room.rows[0])return c.json({error:'room_not_found'},404);
    const target=await pool.query("SELECT id FROM public.app_users WHERE id=$1::uuid",[userId]);
    if(!target.rowCount)return c.json({error:'user_not_found'},404);
    const result=await pool.query(
      `INSERT INTO public.live_room_comment_bans(room_id,user_id,banned_by,reason)
       VALUES($1::uuid,$2::uuid,$3::uuid,$4)
       ON CONFLICT(room_id,user_id) WHERE revoked_at IS NULL
       DO UPDATE SET reason=EXCLUDED.reason,banned_by=EXCLUDED.banned_by,created_at=now()
       RETURNING user_id,created_at`,
      [room.rows[0].id,userId,actor,reason],
    );
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'live_room.comment_user_banned','app_user',$2,$3::jsonb)`,
      [actor,userId,JSON.stringify({reason})],
    );
    await broadcastLiveRoomEvent(pool,'comment_ban',{user_id:userId,banned:true});
    return c.json({success:true,ban:result.rows[0]});
  });

  routes.post('/api/v1/admin/live-room/users/:userId/unban', async (c) => {
    if (!pool) return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'rooms.manage'))return c.json({error:'forbidden'},403);
    const userId=c.req.param('userId');
    if(!/^[0-9a-f-]{36}$/i.test(userId))return c.json({error:'validation_error'},400);
    const room=await pool.query("SELECT id FROM public.live_rooms WHERE code='main' LIMIT 1");
    if(!room.rows[0])return c.json({error:'room_not_found'},404);
    const result=await pool.query(
      `UPDATE public.live_room_comment_bans SET revoked_at=now(),revoked_by=$3::uuid
       WHERE room_id=$1::uuid AND user_id=$2::uuid AND revoked_at IS NULL
       RETURNING user_id`,
      [room.rows[0].id,userId,actor],
    );
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'live_room.comment_user_unbanned','app_user',$2,'{}'::jsonb)`,
      [actor,userId],
    );
    await broadcastLiveRoomEvent(pool,'comment_ban',{user_id:userId,banned:false});
    return c.json({success:true,unbanned:Boolean(result.rowCount)});
  });

  routes.put('/api/v1/admin/live-room', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'rooms.manage')) return c.json({ error: 'forbidden' }, 403);
    const body = await c.req.json().catch(() => null) as any;
    const title = typeof body?.title === 'string' ? body.title.trim() : '';
    const description = typeof body?.description === 'string' ? body.description.trim() : null;
    const status = String(body?.status ?? '');
    const streamUrl = body?.streamUrl === null || body?.streamUrl === '' ? null : body?.streamUrl;
    const adminOnlyPublish = body?.adminOnlyPublish;
    const allowComments = body?.allowComments === true;
    const allowReactions = body?.allowReactions === true;
    const allowGifts = body?.allowGifts === true;
    const questionEnabled = body?.questionEnabled === true;
    const questionText = typeof body?.questionText === 'string' ? body.questionText.trim() : '';
    if (
      !title ||
      title.length > 120 ||
      (description !== null && description.length > 1000) ||
      !['closed','scheduled','live'].includes(status) ||
      typeof adminOnlyPublish !== 'boolean' ||
      questionText.length > 300 ||
      (questionEnabled && !questionText) ||
      (streamUrl !== null && (
        typeof streamUrl !== 'string' ||
        streamUrl.length > 2048 ||
        !/^https:\/\//i.test(streamUrl) ||
        !URL.canParse(streamUrl)
      ))
    ) {
      return c.json({ error: 'validation_error' }, 400);
    }
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const current = await client.query("SELECT id,status FROM public.live_rooms WHERE code='main' FOR UPDATE");
      if (!current.rows[0]) { await client.query('ROLLBACK'); return c.json({ error: 'room_not_found' }, 404); }
      const wasLive = current.rows[0].status === 'live';
      const becomesLive = status === 'live';
      if (wasLive !== becomesLive) {
        await client.query('DELETE FROM public.live_room_reactions WHERE room_id=$1::uuid', [current.rows[0].id]);
      }
      const result = await client.query(
        `UPDATE public.live_rooms SET title=$1,description=$2,status=$3,
          admin_only_publish=$4,allow_comments=$5,allow_reactions=$6,allow_gifts=$7,stream_url=$8,
          question_enabled=$9,question_text=$10,
          audio_delivery_provider=CASE WHEN ($3='live' AND status<>'live') OR $3<>'live'
            THEN 'legacy_webrtc' ELSE audio_delivery_provider END,
          audio_publisher_session_id=CASE WHEN ($3='live' AND status<>'live') OR $3<>'live'
            THEN NULL ELSE audio_publisher_session_id END,
          audio_track_name=CASE WHEN ($3='live' AND status<>'live') OR $3<>'live'
            THEN NULL ELSE audio_track_name END,
          audio_publisher_mid=CASE WHEN ($3='live' AND status<>'live') OR $3<>'live'
            THEN NULL ELSE audio_publisher_mid END,
          audio_published_at=CASE WHEN ($3='live' AND status<>'live') OR $3<>'live'
            THEN NULL ELSE audio_published_at END,
          started_at=CASE WHEN $3='live' AND status<>'live' THEN now() WHEN $3<>'live' THEN started_at ELSE started_at END,
          ended_at=CASE WHEN status='live' AND $3<>'live' THEN now() WHEN $3='live' THEN NULL ELSE ended_at END,
          updated_at=now()
         WHERE code='main'
         RETURNING code,title,description,status,admin_only_publish,allow_comments,allow_reactions,allow_gifts,stream_url,started_at,ended_at,question_enabled,question_text`,
        [title,description,status,adminOnlyPublish,allowComments,allowReactions,allowGifts,streamUrl,questionEnabled,questionEnabled?questionText:null],
      );
      await client.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'live_room.settings_updated','live_room','main',$2::jsonb)`,
        [actor,JSON.stringify({status,streamUrlConfigured:Boolean(streamUrl),adminOnlyPublish,allowComments,allowReactions,allowGifts,questionEnabled,sessionBoundaryChanged:wasLive!==becomesLive})],
      );
      await client.query('COMMIT');
      return c.json({ room: result.rows[0] });
    } catch (error) {
      await client.query('ROLLBACK').catch(()=>undefined);
      console.error('Live room update failed', error);
      return c.json({ error: 'live_room_update_failed' }, 500);
    } finally { client.release(); }
  });

  routes.get('/api/v1/admin/radio/settings', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'content.manage')) return c.json({ error: 'forbidden' }, 403);
    const result = await pool.query(
      `SELECT enabled FROM public.feature_flags WHERE key='radio.enabled' LIMIT 1`,
    );
    return c.json({ enabled: result.rows[0]?.enabled !== false });
  });

  routes.put('/api/v1/admin/radio/settings', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'content.manage')) return c.json({ error: 'forbidden' }, 403);
    const body = await c.req.json().catch(() => null) as any;
    if (typeof body?.enabled !== 'boolean') return c.json({ error: 'validation_error' }, 400);
    const result = await pool.query(
      `INSERT INTO public.feature_flags(key,enabled,rollout_percent,description)
       VALUES('radio.enabled',$1,100,'Global radio availability for HALAWIN users')
       ON CONFLICT(key) DO UPDATE SET enabled=EXCLUDED.enabled,rollout_percent=100,
         description=EXCLUDED.description,updated_at=now()
       RETURNING enabled`,
      [body.enabled],
    );
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'radio.global_setting_updated','platform_feature','radio.enabled',$2::jsonb)`,
      [actor,JSON.stringify({enabled:body.enabled})],
    );
    return c.json({ enabled: result.rows[0]?.enabled === true });
  });
  routes.get('/api/v1/admin/radio/channels', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'content.manage')) return c.json({ error: 'forbidden' }, 403);
    const result = await pool.query(
      `SELECT id,code,title,description,stream_url,cover_object_key,is_active,sort_order,updated_at
       FROM public.radio_channels ORDER BY sort_order,title`,
    );
    return c.json({ channels: result.rows });
  });

  routes.post('/api/v1/admin/radio/channels', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'content.manage')) return c.json({ error: 'forbidden' }, 403);
    const body = await c.req.json().catch(() => null) as any;
    const code = typeof body?.code === 'string' ? body.code.trim().toLowerCase() : '';
    const title = typeof body?.title === 'string' ? body.title.trim() : '';
    const description = typeof body?.description === 'string' ? body.description.trim() : null;
    const streamUrl = body?.streamUrl === null || body?.streamUrl === '' ? null : body?.streamUrl;
    const active = body?.isActive;
    const sortOrder = Number(body?.sortOrder ?? 0);
    if (!/^[a-z0-9][a-z0-9_-]{1,39}$/.test(code) || !title || title.length > 120 ||
        (description && description.length > 1000) || typeof active !== 'boolean' ||
        !Number.isInteger(sortOrder) || sortOrder < 0 || sortOrder > 10000 ||
        (streamUrl !== null && (typeof streamUrl !== 'string' || streamUrl.length > 2048 ||
          !/^https:\/\//i.test(streamUrl) || !URL.canParse(streamUrl)))) {
      return c.json({ error: 'validation_error' }, 400);
    }
    if (active && !streamUrl) return c.json({ error: 'active_channel_requires_stream_url' }, 400);
    try {
      const result = await pool.query(
        `INSERT INTO public.radio_channels(code,title,description,stream_url,is_active,sort_order)
         VALUES($1,$2,$3,$4,$5,$6)
         RETURNING id,code,title,description,stream_url,is_active,sort_order`,
        [code,title,description,streamUrl,active,sortOrder],
      );
      await pool.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'radio.channel_created','radio_channel',$2,$3::jsonb)`,
        [actor,result.rows[0].id,JSON.stringify({code,isActive:active})],
      );
      return c.json({ channel: result.rows[0] }, 201);
    } catch (error) {
      if ((error as {code?:string})?.code === '23505') return c.json({ error: 'radio_channel_code_exists' }, 409);
      console.error('Radio channel create failed', error);
      return c.json({ error: 'radio_channel_create_failed' }, 500);
    }
  });

  routes.put('/api/v1/admin/radio/channels/:id', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'content.manage')) return c.json({ error: 'forbidden' }, 403);
    if (!/^[0-9a-f-]{36}$/i.test(c.req.param('id'))) return c.json({ error: 'validation_error' }, 400);
    const body = await c.req.json().catch(() => null) as any;
    const title = typeof body?.title === 'string' ? body.title.trim() : '';
    const description = typeof body?.description === 'string' ? body.description.trim() : null;
    const streamUrl = body?.streamUrl === null || body?.streamUrl === '' ? null : body?.streamUrl;
    const active = body?.isActive;
    const sortOrder = Number(body?.sortOrder ?? 0);
    if (!title || title.length > 120 || (description && description.length > 1000) ||
        typeof active !== 'boolean' || !Number.isInteger(sortOrder) || sortOrder < 0 || sortOrder > 10000 ||
        (streamUrl !== null && (typeof streamUrl !== 'string' || streamUrl.length > 2048 ||
          !/^https:\/\//i.test(streamUrl) || !URL.canParse(streamUrl)))) {
      return c.json({ error: 'validation_error' }, 400);
    }
    if (active && !streamUrl) {
      const playlist = await pool.query(
        `SELECT 1 FROM public.radio_tracks
         WHERE channel_id=$1::uuid AND is_active=true
         LIMIT 1`,
        [c.req.param('id')],
      );
      if ((playlist.rowCount ?? 0) === 0) {
        return c.json({ error: 'active_channel_requires_stream_or_active_track' }, 400);
      }
    }
    const result = await pool.query(
      `UPDATE public.radio_channels SET title=$2,description=$3,stream_url=$4,
       is_active=$5,sort_order=$6,updated_at=now()
       WHERE id=$1::uuid RETURNING id,code,title,description,stream_url,is_active,sort_order`,
      [c.req.param('id'),title,description,streamUrl,active,sortOrder],
    );
    if (!result.rowCount) return c.json({ error: 'radio_channel_not_found' }, 404);
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'radio.channel_updated','radio_channel',$2,$3::jsonb)`,
      [actor,c.req.param('id'),JSON.stringify({isActive:active,streamUrlConfigured:Boolean(streamUrl)})],
    );
    return c.json({ channel: result.rows[0] });
  });

  routes.get('/api/v1/admin/radio/tracks', async (c) => {
    if (!pool) return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'content.manage'))return c.json({error:'forbidden'},403);
    const channelId=c.req.query('channelId')||null;
    if(channelId!==null&&!/^[0-9a-f-]{36}$/i.test(channelId))return c.json({error:'validation_error'},400);
    const result=await pool.query(
      `SELECT t.id,t.channel_id,t.title,t.object_key,t.mime_type,t.file_size_bytes::text,
              t.duration_seconds,t.sort_order,t.is_active,t.created_at,ch.title AS channel_title
       FROM public.radio_tracks t JOIN public.radio_channels ch ON ch.id=t.channel_id
       WHERE ($1::uuid IS NULL OR t.channel_id=$1::uuid)
       ORDER BY ch.sort_order,t.sort_order,t.created_at DESC LIMIT 300`,[channelId],
    );
    return c.json({tracks:result.rows});
  });

  routes.post('/api/v1/admin/radio/tracks', async (c) => {
    if (!pool) return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'content.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as any;
    const channelId=String(body?.channelId??'');
    const title=typeof body?.title==='string'?body.title.trim():'';
    const objectKey=typeof body?.objectKey==='string'?body.objectKey.trim():'';
    const mimeType=String(body?.mimeType??'');
    const fileSize=Number(body?.fileSizeBytes);
    const sortOrder=Number(body?.sortOrder??0);
    const duration=body?.durationSeconds===null||body?.durationSeconds===undefined?null:Number(body.durationSeconds);
    const allowed=['audio/mpeg','audio/mp4','audio/aac','audio/ogg','audio/wav','audio/x-wav'];
    if(!/^[0-9a-f-]{36}$/i.test(channelId)||!title||title.length>180||
       !objectKey.startsWith(channelId+'/')||objectKey.length>500||!allowed.includes(mimeType)||
       !Number.isSafeInteger(fileSize)||fileSize<1||fileSize>52428800||
       !Number.isInteger(sortOrder)||sortOrder<0||sortOrder>100000||
       (duration!==null&&(!Number.isInteger(duration)||duration<1||duration>86400))){
      return c.json({error:'validation_error'},400);
    }
    const channel=await pool.query('SELECT id FROM public.radio_channels WHERE id=$1::uuid',[channelId]);
    if(!channel.rowCount)return c.json({error:'radio_channel_not_found'},404);
    try{
      const result=await pool.query(
        `INSERT INTO public.radio_tracks(channel_id,title,object_key,mime_type,file_size_bytes,duration_seconds,sort_order,created_by)
         VALUES($1::uuid,$2,$3,$4,$5::bigint,$6,$7,$8::uuid)
         RETURNING id,channel_id,title,object_key,mime_type,file_size_bytes::text,duration_seconds,sort_order,is_active`,
        [channelId,title,objectKey,mimeType,String(fileSize),duration,sortOrder,actor],
      );
      await pool.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'radio.track_uploaded','radio_track',$2,$3::jsonb)`,
        [actor,result.rows[0].id,JSON.stringify({channelId,title,fileSizeBytes:fileSize})],
      );
      return c.json({track:result.rows[0]},201);
    }catch(error){
      if((error as {code?:string})?.code==='23505')return c.json({error:'radio_track_object_exists'},409);
      console.error('Radio track insert failed',error);return c.json({error:'radio_track_create_failed'},500);
    }
  });

  routes.put('/api/v1/admin/radio/tracks/:id', async (c) => {
    if(!pool)return c.json({error:'service_not_configured'},503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'content.manage'))return c.json({error:'forbidden'},403);
    if(!/^[0-9a-f-]{36}$/i.test(c.req.param('id')))return c.json({error:'validation_error'},400);
    const body=await c.req.json().catch(()=>null) as any;
    const title=typeof body?.title==='string'?body.title.trim():null;
    const active=body?.isActive;
    const sortOrder=Number(body?.sortOrder);
    if((title!==null&&(!title||title.length>180))||typeof active!=='boolean'||
       !Number.isInteger(sortOrder)||sortOrder<0||sortOrder>100000)return c.json({error:'validation_error'},400);
    const result=await pool.query(
      `UPDATE public.radio_tracks SET title=COALESCE($2,title),is_active=$3,sort_order=$4,updated_at=now()
       WHERE id=$1::uuid RETURNING id,title,is_active,sort_order`,
      [c.req.param('id'),title,active,sortOrder],
    );
    if(!result.rowCount)return c.json({error:'radio_track_not_found'},404);
    return c.json({track:result.rows[0]});
  });

  routes.get('/api/v1/admin/radio/programs', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'content.manage')) return c.json({ error: 'forbidden' }, 403);
    const channelId = c.req.query('channelId') || null;
    const result = await pool.query(
      `SELECT p.id,p.channel_id,p.title,p.host_name,p.description,p.starts_at,p.ends_at,p.is_published,
              ch.title AS channel_title
       FROM public.radio_programs p JOIN public.radio_channels ch ON ch.id=p.channel_id
       WHERE ($1::uuid IS NULL OR p.channel_id=$1::uuid)
       ORDER BY p.starts_at DESC LIMIT 200`,
      [channelId],
    );
    return c.json({ programs: result.rows });
  });

  routes.post('/api/v1/admin/radio/programs', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool, actor, 'content.manage')) return c.json({ error: 'forbidden' }, 403);
    const body = await c.req.json().catch(() => null) as any;
    const channelId = body?.channelId;
    const title = typeof body?.title === 'string' ? body.title.trim() : '';
    const host = typeof body?.hostName === 'string' ? body.hostName.trim() : null;
    const description = typeof body?.description === 'string' ? body.description.trim() : null;
    const starts = Date.parse(String(body?.startsAt ?? ''));
    const ends = Date.parse(String(body?.endsAt ?? ''));
    const published = body?.isPublished;
    if (typeof channelId !== 'string' || !/^[0-9a-f-]{36}$/i.test(channelId) ||
        !title || title.length > 120 || (host && host.length > 120) ||
        (description && description.length > 1000) || !Number.isFinite(starts) ||
        !Number.isFinite(ends) || ends <= starts || typeof published !== 'boolean') {
      return c.json({ error: 'validation_error' }, 400);
    }
    const result = await pool.query(
      `INSERT INTO public.radio_programs(channel_id,title,host_name,description,starts_at,ends_at,is_published)
       VALUES($1::uuid,$2,$3,$4,$5::timestamptz,$6::timestamptz,$7)
       RETURNING id,channel_id,title,host_name,description,starts_at,ends_at,is_published`,
      [channelId,title,host,description,new Date(starts).toISOString(),new Date(ends).toISOString(),published],
    );
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'radio.program_created','radio_program',$2,$3::jsonb)`,
      [actor,result.rows[0].id,JSON.stringify({channelId,title,isPublished:published})],
    );
    return c.json({ program: result.rows[0] }, 201);
  });




  // WebRTC signaling is carried over authenticated, short-lived database events.
  routes.get('/api/v1/admin/live-room/signals', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'rooms.manage'))return c.json({error:'forbidden'},403);
    const afterRaw=c.req.query('afterId');
    const room=await pool.query("SELECT id FROM public.live_rooms WHERE code='main'");
    if(!room.rows[0])return c.json({signals:[],cursor:0});
    if(afterRaw===undefined){
      const cursor=await pool.query('SELECT COALESCE(max(id),0)::text AS cursor FROM public.live_room_signals WHERE room_id=$1::uuid',[room.rows[0].id]);
      return c.json({signals:[],cursor:Number(cursor.rows[0]?.cursor??0)});
    }
    const after=Number(afterRaw);
    if(!Number.isSafeInteger(after)||after<0)return c.json({error:'validation_error'},400);
    const result=await pool.query(
      `SELECT id,sender_id,sender_role,target_id,event_type,payload,created_at
       FROM public.live_room_signals
       WHERE room_id=$1::uuid AND id>$2 AND sender_role='customer'
         AND (target_id IS NULL OR target_id=$3)
       ORDER BY id LIMIT 100`,
      [room.rows[0].id,after,actor],
    );
    return c.json({signals:result.rows});
  });

  routes.post('/api/v1/admin/live-room/signals', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'rooms.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as any;
    const eventType=String(body?.eventType??'');
    const target=body?.targetId===null||body?.targetId===undefined?null:String(body.targetId);
    const payload=body?.payload??{};
    if(!['offer','ice','leave'].includes(eventType)||(target!==null&&target.length>80)||
       payload===null||typeof payload!=='object'||Array.isArray(payload)||JSON.stringify(payload).length>12000)return c.json({error:'validation_error'},400);
    const room=await pool.query("SELECT id,status FROM public.live_rooms WHERE code='main'");
    if(!room.rows[0]||room.rows[0].status!=='live')return c.json({error:'room_not_live'},409);
    await pool.query("DELETE FROM public.live_room_signals WHERE created_at<now()-interval '10 minutes'");
    const result=await pool.query(
      `INSERT INTO public.live_room_signals(room_id,sender_id,sender_role,target_id,event_type,payload)
       VALUES($1::uuid,$2,'admin',$3,$4,$5::jsonb) RETURNING id`,
      [room.rows[0].id,actor,target,eventType,JSON.stringify(payload)],
    );
    return c.json({id:result.rows[0].id});
  });

  routes.get('/api/v1/live-room/signals', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    const afterRaw=c.req.query('afterId');
    const room=await pool.query("SELECT id,status FROM public.live_rooms WHERE code='main'");
    if(!room.rows[0]||room.rows[0].status!=='live')return c.json({signals:[],roomLive:false,cursor:0});
    if(afterRaw===undefined){
      const cursor=await pool.query('SELECT COALESCE(max(id),0)::text AS cursor FROM public.live_room_signals WHERE room_id=$1::uuid',[room.rows[0].id]);
      return c.json({signals:[],roomLive:true,cursor:Number(cursor.rows[0]?.cursor??0)});
    }
    const after=Number(afterRaw);
    if(!Number.isSafeInteger(after)||after<0)return c.json({error:'validation_error'},400);
    const result=await pool.query(
      `SELECT id,sender_id,sender_role,target_id,event_type,payload,created_at
       FROM public.live_room_signals
       WHERE room_id=$1::uuid AND id>$2 AND sender_role='admin'
         AND (target_id IS NULL OR target_id=$3)
       ORDER BY id LIMIT 100`,
      [room.rows[0].id,after,userId],
    );
    return c.json({signals:result.rows,roomLive:true});
  });

  routes.post('/api/v1/live-room/signals', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    const body=await c.req.json().catch(()=>null) as any;
    const eventType=String(body?.eventType??'');
    const target=body?.targetId===null||body?.targetId===undefined?null:String(body.targetId);
    const payload=body?.payload??{};
    if(!['join','answer','ice','leave'].includes(eventType)||(target!==null&&target.length>80)||
       payload===null||typeof payload!=='object'||Array.isArray(payload)||JSON.stringify(payload).length>12000)return c.json({error:'validation_error'},400);
    const room=await pool.query("SELECT id,status,admin_only_publish FROM public.live_rooms WHERE code='main'");
    if(!room.rows[0]||room.rows[0].status!=='live'||room.rows[0].admin_only_publish!==true)return c.json({error:'room_not_live'},409);
    await pool.query("DELETE FROM public.live_room_signals WHERE created_at<now()-interval '10 minutes'");
    const result=await pool.query(
      `INSERT INTO public.live_room_signals(room_id,sender_id,sender_role,target_id,event_type,payload)
       VALUES($1::uuid,$2,'customer',$3,$4,$5::jsonb) RETURNING id`,
      [room.rows[0].id,userId,target,eventType,JSON.stringify(payload)],
    );
    return c.json({id:result.rows[0].id});
  });


  routes.get('/api/v1/live-room/audio/ice-servers', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId = await verifyCustomer(c, pool);
    if (!userId) return c.json({ error: 'unauthorized' }, 401);
    return c.json(await cloudflareTurnIceServers(userId.replace(/-/g, '').slice(0, 32)));
  });

  routes.post('/api/v1/live-room/audio/subscribe', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId = await verifyCustomer(c, pool);
    if (!userId) return c.json({ error: 'unauthorized' }, 401);
    const room = await pool.query(
      `SELECT id,status,audio_delivery_provider,audio_publisher_session_id,audio_track_name
       FROM public.live_rooms WHERE code='main' LIMIT 1`,
    );
    const row = room.rows[0];
    if (!row || row.status !== 'live') return c.json({ error: 'live_room_not_active' }, 409);
    if (row.audio_delivery_provider !== 'cloudflare_realtime_sfu' ||
        !row.audio_publisher_session_id || !row.audio_track_name) {
      return c.json({ error: 'sfu_publication_not_ready' }, 409);
    }
    let appId: string;
    let appSecret: string;
    try {
      ({ appId, appSecret } = cloudflareRealtimeCredentials());
    } catch {
      return c.json({ error: 'audio_service_not_configured' }, 503);
    }
    try {
      const created = await cloudflareRealtimeRequest(appId, appSecret, '/sessions/new', 'POST');
      const subscriberSessionId = typeof created.sessionId === 'string' ? created.sessionId : '';
      if (!subscriberSessionId) throw new Error('cloudflare_sfu_session_missing');
      const subscribed = await cloudflareRealtimeRequest(
        appId, appSecret, `/sessions/${encodeURIComponent(subscriberSessionId)}/tracks/new`, 'POST', {
          tracks: [{
            location: 'remote',
            sessionId: row.audio_publisher_session_id,
            trackName: row.audio_track_name,
          }],
        },
      );
      const trackResult = Array.isArray(subscribed.tracks) ? subscribed.tracks[0] : null;
      const offer = subscribed.sessionDescription;
      if (!trackResult || trackResult.errorCode || trackResult.error ||
          !offer || offer.type !== 'offer' || typeof offer.sdp !== 'string') {
        throw new Error('cloudflare_sfu_subscribe_rejected');
      }
      const sessionToken = await new SignJWT({
        sfuSessionId: subscriberSessionId,
        roomId: row.id,
      })
        .setProtectedHeader({ alg: 'HS256' })
        .setSubject(userId)
        .setIssuer(ISSUER)
        .setAudience(AUDIENCE)
        .setIssuedAt()
        .setExpirationTime('10m')
        .sign(await signingKey(pool));
      return c.json({
        subscriberSessionId,
        sessionToken,
        sessionDescription: offer,
      });
    } catch (error) {
      console.error('Cloudflare audio subscribe failed', error);
      return c.json({ error: 'audio_subscribe_failed' }, 502);
    }
  });

  routes.put('/api/v1/live-room/audio/renegotiate', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId = await verifyCustomer(c, pool);
    if (!userId) return c.json({ error: 'unauthorized' }, 401);
    const body = await c.req.json().catch(() => null) as any;
    const token = typeof body?.sessionToken === 'string' ? body.sessionToken : '';
    const sdp = body?.sessionDescription?.sdp;
    const type = body?.sessionDescription?.type;
    if (!token || type !== 'answer' || typeof sdp !== 'string' || sdp.length < 20 || sdp.length > 200000) {
      return c.json({ error: 'invalid_sfu_answer' }, 400);
    }
    let subscriberSessionId = '';
    try {
      const verified = await jwtVerify(token, await signingKey(pool), {
        issuer: ISSUER,
        audience: AUDIENCE,
      });
      if (verified.payload.sub !== userId || typeof verified.payload.sfuSessionId !== 'string') {
        return c.json({ error: 'invalid_audio_session' }, 403);
      }
      subscriberSessionId = verified.payload.sfuSessionId;
    } catch {
      return c.json({ error: 'invalid_audio_session' }, 403);
    }
    try {
      const { appId, appSecret } = cloudflareRealtimeCredentials();
      await cloudflareRealtimeRequest(
        appId, appSecret, `/sessions/${encodeURIComponent(subscriberSessionId)}/renegotiate`, 'PUT', {
          sessionDescription: { type: 'answer', sdp },
        },
      );
      return c.json({ success: true });
    } catch (error) {
      console.error('Cloudflare audio renegotiation failed', error);
      return c.json({ error: 'audio_renegotiation_failed' }, 502);
    }
  });

  routes.get('/api/v1/live-room', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    const room=await pool.query(
      `SELECT id,code,title,description,status,admin_only_publish,allow_comments,allow_reactions,allow_gifts,
              stream_url,started_at,question_enabled,question_text,
              audio_delivery_provider,audio_publisher_session_id,audio_track_name
       FROM public.live_rooms WHERE code='main' LIMIT 1`,
    );
    if(!room.rows[0])return c.json({error:'room_not_found'},404);
    const gifts = room.rows[0].status === 'live'
      ? await pool.query(
          `SELECT g.id,g.quantity,g.total_tokens::text,g.created_at,p.display_name,cat.title AS gift_title,cat.icon_key
           FROM public.live_room_gifts g
           JOIN public.gift_catalog cat ON cat.id=g.gift_id
           LEFT JOIN public.user_profiles p ON p.user_id=g.sender_user_id
           WHERE g.room_id=$1::uuid AND g.created_at >= $2::timestamptz
           ORDER BY g.created_at DESC LIMIT 30`,
          [room.rows[0].id,room.rows[0].started_at],
        )
      : { rows: [] };
    const reactions = room.rows[0].status === 'live'
      ? await pool.query(
          `SELECT r.id,r.reaction_code,r.created_at,p.display_name,p.public_id
           FROM public.live_room_reactions r
           LEFT JOIN public.user_profiles p ON p.user_id=r.user_id
           WHERE r.room_id=$1::uuid AND r.created_at >= $2::timestamptz
           ORDER BY r.created_at DESC LIMIT 40`,
          [room.rows[0].id,room.rows[0].started_at],
        )
      : { rows: [] };
    const catalog = await pool.query(
      'SELECT code,title,icon_key,token_cost::text FROM public.gift_catalog WHERE is_active=true ORDER BY sort_order,title',
    );
    const ban = room.rows[0].status === 'live'
      ? await pool.query(
          `SELECT 1 FROM public.live_room_comment_bans
           WHERE room_id=$1::uuid AND user_id=$2::uuid AND revoked_at IS NULL LIMIT 1`,
          [room.rows[0].id,userId],
        )
      : { rowCount: 0 };
    return c.json({
      room: room.rows[0],
      comments: [],
      gifts: gifts.rows,
      reactions: reactions.rows,
      catalog: catalog.rows,
      commentBanned: Boolean(ban.rowCount),
    });
  });

  routes.post('/api/v1/live-room/comments', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    const body=await c.req.json().catch(()=>null) as any;
    const message=typeof body?.body==='string'?body.body.trim():'';
    if(!message||message.length>500)return c.json({error:'validation_error'},400);
    const room=await pool.query(
      `SELECT id,status,allow_comments,started_at FROM public.live_rooms WHERE code='main'`,
    );
    if(!room.rows[0]||room.rows[0].status!=='live'||room.rows[0].allow_comments!==true)
      return c.json({error:'comments_unavailable'},409);
    const banned=await pool.query(
      `SELECT 1 FROM public.live_room_comment_bans
       WHERE room_id=$1::uuid AND user_id=$2::uuid AND revoked_at IS NULL LIMIT 1`,
      [room.rows[0].id,userId],
    );
    if(banned.rowCount)return c.json({error:'comments_banned'},403);
    const identity=await pool.query(
      `SELECT p.display_name,p.public_id,
              sub.plan_code_snapshot AS membership_code,sub.plan_title_snapshot AS membership_title,
              sub.badge_key_snapshot AS membership_badge_key,sub.badge_color_snapshot AS membership_badge_color,
              sub.comment_style_snapshot AS membership_comment_style,
              sub.profile_frame_key_snapshot AS profile_frame_key,
              sub.comment_frame_key_snapshot AS comment_frame_key
       FROM public.user_profiles p
       LEFT JOIN LATERAL (
         SELECT s.plan_code_snapshot,s.plan_title_snapshot,s.badge_key_snapshot,s.badge_color_snapshot,
                s.comment_style_snapshot,s.profile_frame_key_snapshot,s.comment_frame_key_snapshot
         FROM public.user_subscriptions s
         WHERE s.user_id=p.user_id AND s.status='active' AND s.ends_at>now()
         ORDER BY s.ends_at DESC LIMIT 1
       ) sub ON true WHERE p.user_id=$1::uuid`,
      [userId],
    );
    const comment = {
      id: randomUUID(),
      user_id: userId,
      body: message,
      created_at: new Date().toISOString(),
      ...(identity.rows[0] ?? { display_name: 'عضو' }),
    };
    try {
      await broadcastLiveRoomEvent(pool,'comment',comment);
    } catch (error) {
      console.error('Live room comment broadcast failed',error);
      return c.json({error:'comment_delivery_failed'},503);
    }
    return c.json({success:true,comment},201);
  });

  routes.post('/api/v1/live-room/reactions', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    const body=await c.req.json().catch(()=>null) as any;
    const code=typeof body?.reactionCode==='string'?body.reactionCode:'';
    if(!['like','heart','laugh','clap','wow','cry','happy','angry'].includes(code))return c.json({error:'validation_error'},400);
    const room=await pool.query("SELECT id,status,allow_reactions FROM public.live_rooms WHERE code='main'");
    if(!room.rows[0]||room.rows[0].status!=='live'||room.rows[0].allow_reactions!==true)return c.json({error:'reactions_unavailable'},409);
    await pool.query(
      `INSERT INTO public.live_room_reactions(room_id,user_id,reaction_code)
       VALUES($1::uuid,$2::uuid,$3)`,
      [room.rows[0].id,userId,code],
    );
    return c.json({success:true,reactionCode:code});
  });

  // Token marketplace: customer checkout and audited administrator fulfillment.
  routes.get('/api/v1/marketplace', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId = await verifyCustomer(c, pool);
    if (!userId) return c.json({ error: 'unauthorized' }, 401);
    const [products, balance] = await Promise.all([
      pool.query(
        `SELECT mp.id,mp.code,mp.title,mp.description,mp.image_url,
                mp.token_price::text AS list_token_price,
                ceil(mp.token_price::numeric*(100-COALESCE(sub.discount_percent_snapshot,0))/100)::bigint::text AS token_price,
                COALESCE(sub.discount_percent_snapshot,0) AS discount_percent,
                mp.stock_total,mp.stock_remaining,mp.funding_source,mp.sponsor_name
         FROM public.market_products mp
         LEFT JOIN LATERAL (
           SELECT s.discount_percent_snapshot FROM public.user_subscriptions s
           WHERE s.user_id=$1::uuid AND s.status='active' AND s.ends_at>now()
           ORDER BY s.ends_at DESC LIMIT 1
         ) sub ON true
         WHERE mp.is_active=true AND (mp.stock_total IS NULL OR mp.stock_remaining>0)
         ORDER BY mp.created_at DESC LIMIT 100`,
        [userId],
      ),
      pool.query(
        `SELECT balance::text FROM public.ledger_account_balances
         WHERE owner_user_id=$1::uuid AND unit_code='TOKENS' LIMIT 1`,
        [userId],
      ),
    ]);
    return c.json({ products: products.rows, tokenBalance: balance.rows[0]?.balance ?? '0' });
  });

  routes.get('/api/v1/marketplace/orders', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId = await verifyCustomer(c, pool);
    if (!userId) return c.json({ error: 'unauthorized' }, 401);
    const result = await pool.query(
      `SELECT id,product_code_snapshot,product_title_snapshot,image_url_snapshot,quantity,
              token_unit_price::text,token_total::text,list_token_unit_price::text,
              discount_percent_snapshot,status,delivery_reference,admin_note,
              created_at,updated_at,delivered_at
       FROM public.market_orders WHERE user_id=$1::uuid
       ORDER BY created_at DESC LIMIT 100`,
      [userId],
    );
    return c.json({ orders: result.rows });
  });

  routes.post('/api/v1/marketplace/orders', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId = await verifyCustomer(c, pool);
    if (!userId) return c.json({ error: 'unauthorized' }, 401);
    const body = await c.req.json().catch(() => null) as any;
    const productId = body?.productId;
    const quantity = Number(body?.quantity);
    const key = typeof body?.idempotencyKey === 'string' ? body.idempotencyKey.trim() : '';
    if (typeof productId !== 'string' || !/^[0-9a-f-]{36}$/i.test(productId) ||
        !Number.isInteger(quantity) || quantity < 1 || quantity > 100 || key.length < 8 || key.length > 160) {
      return c.json({ error: 'validation_error' }, 400);
    }
    const previous = await pool.query(
      `SELECT id,status,token_total::text,product_title_snapshot
       FROM public.market_orders WHERE user_id=$1::uuid AND idempotency_key=$2`,
      [userId,key],
    );
    if (previous.rowCount === 1) return c.json({ success: true, order: previous.rows[0], replayed: true });
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const profile = await client.query(
        'SELECT profile_completed,status FROM public.app_users WHERE id=$1::uuid FOR UPDATE',
        [userId],
      );
      if (profile.rows[0]?.profile_completed !== true || profile.rows[0]?.status !== 'active') {
        await client.query('ROLLBACK');
        return c.json({ error: 'account_restricted' }, 403);
      }
      const productResult = await client.query(
        'SELECT * FROM public.market_products WHERE id=$1::uuid AND is_active=true FOR UPDATE',
        [productId],
      );
      if (productResult.rowCount !== 1) {
        await client.query('ROLLBACK');
        return c.json({ error: 'product_unavailable' }, 404);
      }
      const product = productResult.rows[0];
      if (product.stock_total !== null && Number(product.stock_remaining) < quantity) {
        await client.query('ROLLBACK');
        return c.json({ error: 'insufficient_stock' }, 409);
      }
      const membership = await client.query(
        `SELECT discount_percent_snapshot FROM public.user_subscriptions
         WHERE user_id=$1::uuid AND status='active' AND ends_at>now()
         ORDER BY ends_at DESC LIMIT 1`,[userId],
      );
      const discountPercent = Number(membership.rows[0]?.discount_percent_snapshot ?? 0);
      const listUnitPrice = BigInt(String(product.token_price));
      const unitPrice = (listUnitPrice * BigInt(100 - discountPercent) + 99n) / 100n;
      const total = unitPrice * BigInt(quantity);
      if (total <= 0n || total > 9007199254740991n) {
        await client.query('ROLLBACK');
        return c.json({ error: 'invalid_order_total' }, 400);
      }
      await client.query(
        `INSERT INTO public.ledger_accounts(owner_user_id,unit_code,account_kind)
         VALUES($1::uuid,'TOKENS','user')
         ON CONFLICT(owner_user_id,unit_code) WHERE owner_user_id IS NOT NULL DO NOTHING`,
        [userId],
      );
      const accounts = await client.query(
        `SELECT id,account_kind FROM public.ledger_accounts
         WHERE unit_code='TOKENS' AND
           ((owner_user_id=$1::uuid AND account_kind='user') OR
            (account_code='tokens_issuance' AND account_kind='system'))
         FOR UPDATE`,
        [userId],
      );
      const userAccount = accounts.rows.find((row:any) => row.account_kind === 'user');
      const issuance = accounts.rows.find((row:any) => row.account_kind === 'system');
      if (!userAccount || !issuance) throw new Error('market_ledger_accounts_missing');
      const balanceResult = await client.query(
        'SELECT balance::text FROM public.ledger_account_balances WHERE account_id=$1::uuid',
        [userAccount.id],
      );
      const balance = BigInt(balanceResult.rows[0]?.balance ?? '0');
      if (balance < total) {
        await client.query('ROLLBACK');
        return c.json({ error: 'insufficient_tokens', available: balance.toString(), required: total.toString() }, 409);
      }
      const orderId = randomUUID();
      const transaction = await client.query(
        `INSERT INTO public.ledger_transactions
         (unit_code,transaction_type,source_type,source_id,idempotency_key,status,actor_customer_user_id,metadata)
         VALUES('TOKENS','marketplace_purchase','market_order',$1,$2,'draft',$3::uuid,$4::jsonb)
         RETURNING id`,
        [orderId,`market-order:${key}`,userId,JSON.stringify({productId,quantity,listUnitPrice:listUnitPrice.toString(),unitPrice:unitPrice.toString(),discountPercent,total:total.toString()})],
      );
      await client.query(
        `INSERT INTO public.ledger_entries(transaction_id,account_id,unit_code,side,amount)
         VALUES($1::uuid,$2::uuid,'TOKENS','debit',$4::bigint),
               ($1::uuid,$3::uuid,'TOKENS','credit',$4::bigint)`,
        [transaction.rows[0].id,userAccount.id,issuance.id,total.toString()],
      );
      await client.query(
        "UPDATE public.ledger_transactions SET status='posted',posted_at=now() WHERE id=$1::uuid",
        [transaction.rows[0].id],
      );
      if (product.stock_total !== null) {
        await client.query(
          'UPDATE public.market_products SET stock_remaining=stock_remaining-$2,updated_at=now() WHERE id=$1::uuid',
          [productId,quantity],
        );
      }
      const order = await client.query(
        `INSERT INTO public.market_orders
         (id,user_id,product_id,product_code_snapshot,product_title_snapshot,image_url_snapshot,
          quantity,token_unit_price,token_total,list_token_unit_price,discount_percent_snapshot,
          status,ledger_transaction_id,idempotency_key)
         VALUES($1::uuid,$2::uuid,$3::uuid,$4,$5,$6,$7,$8::bigint,$9::bigint,$10::bigint,$11,
                'pending_review',$12::uuid,$13)
         RETURNING id,status,product_title_snapshot,quantity,token_unit_price::text,token_total::text,
                   list_token_unit_price::text,discount_percent_snapshot,created_at`,
        [orderId,userId,productId,product.code,product.title,product.image_url,quantity,
          unitPrice.toString(),total.toString(),listUnitPrice.toString(),discountPercent,transaction.rows[0].id,key],
      );
      await client.query(
        `INSERT INTO public.user_notifications(user_id,notification_type,title,body,payload)
         VALUES($1::uuid,'market_order','تم استلام طلبك','طلبك قيد المراجعة والتجهيز.',$2::jsonb)`,
        [userId,JSON.stringify({orderId,productId})],
      );
      await client.query('COMMIT');
      return c.json({ success: true, order: order.rows[0] }, 201);
    } catch (error) {
      await client.query('ROLLBACK').catch(() => undefined);
      if ((error as {code?:string})?.code === '23505') {
        const replay = await pool.query(
          'SELECT id,status,token_total::text,product_title_snapshot FROM public.market_orders WHERE user_id=$1::uuid AND idempotency_key=$2',
          [userId,key],
        );
        if (replay.rowCount === 1) return c.json({ success: true, order: replay.rows[0], replayed: true });
        return c.json({ error: 'idempotency_key_already_used' }, 409);
      }
      console.error('Marketplace order failed', error);
      return c.json({ error: 'marketplace_order_failed' }, 500);
    } finally {
      client.release();
    }
  });

  routes.get('/api/v1/admin/market/products', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c,jwks,issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool,actor,'market.manage')) return c.json({ error: 'forbidden' }, 403);
    const result = await pool.query('SELECT * FROM public.market_products ORDER BY created_at DESC LIMIT 200');
    return c.json({ products: result.rows });
  });

  routes.post('/api/v1/admin/market/products', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c,jwks,issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool,actor,'market.manage')) return c.json({ error: 'forbidden' }, 403);
    const body = await c.req.json().catch(() => null) as any;
    const code = typeof body?.code === 'string' ? body.code.trim().toLowerCase() : '';
    const title = typeof body?.title === 'string' ? body.title.trim() : '';
    const description = typeof body?.description === 'string' ? body.description.trim() : null;
    const imageUrl = body?.imageUrl === null || body?.imageUrl === '' ? null : body?.imageUrl;
    const price = positiveInt(body?.tokenPrice);
    const stock = body?.stockTotal === null || body?.stockTotal === undefined || body?.stockTotal === '' ? null : Number(body.stockTotal);
    const funding = String(body?.fundingSource ?? 'admin');
    const sponsor = typeof body?.sponsorName === 'string' ? body.sponsorName.trim() : null;
    const active = body?.isActive;
    if (!/^[a-z0-9][a-z0-9_-]{1,59}$/.test(code) || !title || title.length > 180 ||
        (description && description.length > 2000) || !price ||
        (stock !== null && (!Number.isInteger(stock) || stock < 0 || stock > 1000000)) ||
        !['admin','sponsor','shared'].includes(funding) ||
        (funding === 'sponsor' && !sponsor) || typeof active !== 'boolean' ||
        (imageUrl !== null && (typeof imageUrl !== 'string' || imageUrl.length > 2048 || !/^https:\/\//i.test(imageUrl) || !URL.canParse(imageUrl)))) {
      return c.json({ error: 'validation_error' }, 400);
    }
    try {
      const result = await pool.query(
        `INSERT INTO public.market_products
         (code,title,description,image_url,token_price,stock_total,stock_remaining,funding_source,sponsor_name,is_active,created_by,updated_by)
         VALUES($1,$2,$3,$4,$5::bigint,$6,$7,$8,$9,$10,$11::uuid,$11::uuid)
         RETURNING *`,
        [code,title,description,imageUrl,price.toString(),stock,stock ?? 0,funding,sponsor,active,actor],
      );
      await pool.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'market.product_created','market_product',$2,$3::jsonb)`,
        [actor,result.rows[0].id,JSON.stringify({code,title,tokenPrice:price.toString(),stockTotal:stock,funding})],
      );
      return c.json({ product: result.rows[0] }, 201);
    } catch (error) {
      if ((error as {code?:string})?.code === '23505') return c.json({ error: 'product_code_exists' }, 409);
      console.error('Market product create failed', error);
      return c.json({ error: 'market_product_create_failed' }, 500);
    }
  });

  routes.put('/api/v1/admin/market/products/:id', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c,jwks,issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool,actor,'market.manage')) return c.json({ error: 'forbidden' }, 403);
    if (!/^[0-9a-f-]{36}$/i.test(c.req.param('id'))) return c.json({ error: 'validation_error' }, 400);
    const body = await c.req.json().catch(() => null) as any;
    const title = typeof body?.title === 'string' ? body.title.trim() : '';
    const description = typeof body?.description === 'string' ? body.description.trim() : null;
    const imageUrl = body?.imageUrl === null || body?.imageUrl === '' ? null : body?.imageUrl;
    const price = positiveInt(body?.tokenPrice);
    const stock = body?.stockTotal === null || body?.stockTotal === undefined || body?.stockTotal === '' ? null : Number(body.stockTotal);
    const funding = String(body?.fundingSource ?? 'admin');
    const sponsor = typeof body?.sponsorName === 'string' ? body.sponsorName.trim() : null;
    const active = body?.isActive;
    if (!title || title.length > 180 || (description && description.length > 2000) || !price ||
        (stock !== null && (!Number.isInteger(stock) || stock < 0 || stock > 1000000)) ||
        !['admin','sponsor','shared'].includes(funding) ||
        (funding === 'sponsor' && !sponsor) || typeof active !== 'boolean' ||
        (imageUrl !== null && (typeof imageUrl !== 'string' || imageUrl.length > 2048 || !/^https:\/\//i.test(imageUrl) || !URL.canParse(imageUrl)))) {
      return c.json({ error: 'validation_error' }, 400);
    }
    const result = await pool.query(
      `UPDATE public.market_products SET title=$2,description=$3,image_url=$4,token_price=$5::bigint,
       stock_total=$6,stock_remaining=CASE WHEN $6 IS NULL THEN stock_remaining ELSE LEAST(stock_remaining,$6) END,
       funding_source=$7,sponsor_name=$8,is_active=$9,updated_by=$10::uuid,updated_at=now()
       WHERE id=$1::uuid RETURNING *`,
      [c.req.param('id'),title,description,imageUrl,price.toString(),stock,funding,sponsor,active,actor],
    );
    if (!result.rowCount) return c.json({ error: 'product_not_found' }, 404);
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'market.product_updated','market_product',$2,$3::jsonb)`,
      [actor,c.req.param('id'),JSON.stringify({tokenPrice:price.toString(),stockTotal:stock,isActive:active})],
    );
    return c.json({ product: result.rows[0] });
  });

  routes.get('/api/v1/admin/market/orders', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c,jwks,issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool,actor,'market.manage')) return c.json({ error: 'forbidden' }, 403);
    const status = c.req.query('status') || null;
    const result = await pool.query(
      `SELECT o.*,u.phone_e164,p.display_name
       FROM public.market_orders o
       JOIN public.app_users u ON u.id=o.user_id
       LEFT JOIN public.user_profiles p ON p.user_id=u.id
       WHERE ($1::text IS NULL OR o.status=$1)
       ORDER BY CASE WHEN o.status='pending_review' THEN 0 ELSE 1 END,o.created_at DESC
       LIMIT 250`,
      [status],
    );
    return c.json({ orders: result.rows });
  });

  routes.post('/api/v1/admin/market/orders/:id/review', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c,jwks,issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    if (!await can(pool,actor,'market.manage')) return c.json({ error: 'forbidden' }, 403);
    if (!/^[0-9a-f-]{36}$/i.test(c.req.param('id'))) return c.json({ error: 'validation_error' }, 400);
    const body = await c.req.json().catch(() => null) as any;
    const action = String(body?.action ?? '');
    const note = typeof body?.note === 'string' ? body.note.trim() : null;
    const deliveryReference = typeof body?.deliveryReference === 'string' ? body.deliveryReference.trim() : null;
    if (!['approve','ready','deliver','cancel'].includes(action) ||
        (note && note.length > 500) || (action === 'deliver' && (!deliveryReference || deliveryReference.length < 3 || deliveryReference.length > 200))) {
      return c.json({ error: 'validation_error' }, 400);
    }
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const found = await client.query('SELECT * FROM public.market_orders WHERE id=$1::uuid FOR UPDATE',[c.req.param('id')]);
      if (found.rowCount !== 1) {
        await client.query('ROLLBACK');
        return c.json({ error: 'order_not_found' }, 404);
      }
      const order = found.rows[0];
      const next = action === 'approve' ? 'approved' : action === 'ready' ? 'ready_for_delivery' : action === 'deliver' ? 'delivered' : 'cancelled';
      const allowed:Record<string,string[]> = {
        pending_review:['approved','cancelled'],
        approved:['ready_for_delivery','cancelled'],
        ready_for_delivery:['delivered','cancelled'],
      };
      if (!allowed[order.status]?.includes(next)) {
        await client.query('ROLLBACK');
        return c.json({ error: 'invalid_order_transition' }, 409);
      }
      if (next === 'cancelled') {
        await client.query(
          `INSERT INTO public.ledger_accounts(owner_user_id,unit_code,account_kind)
           VALUES($1::uuid,'TOKENS','user')
           ON CONFLICT(owner_user_id,unit_code) WHERE owner_user_id IS NOT NULL DO NOTHING`,
          [order.user_id],
        );
        const accounts = await client.query(
          `SELECT id,account_kind FROM public.ledger_accounts
           WHERE unit_code='TOKENS' AND
             ((owner_user_id=$1::uuid AND account_kind='user') OR
              (account_code='tokens_issuance' AND account_kind='system'))
           FOR UPDATE`,
          [order.user_id],
        );
        const userAccount = accounts.rows.find((row:any) => row.account_kind === 'user');
        const issuance = accounts.rows.find((row:any) => row.account_kind === 'system');
        if (!userAccount || !issuance) throw new Error('market_refund_accounts_missing');
        const refundTx = await client.query(
          `INSERT INTO public.ledger_transactions
           (unit_code,transaction_type,source_type,source_id,idempotency_key,status,actor_user_id,metadata)
           VALUES('TOKENS','marketplace_refund','market_order_refund',$1,$2,'draft',$3::uuid,$4::jsonb)
           RETURNING id`,
          [order.id,`market-refund:${order.id}`,actor,JSON.stringify({orderId:order.id,reason:note ?? 'order_cancelled'})],
        );
        await client.query(
          `INSERT INTO public.ledger_entries(transaction_id,account_id,unit_code,side,amount)
           VALUES($1::uuid,$2::uuid,'TOKENS','debit',$4::bigint),
                 ($1::uuid,$3::uuid,'TOKENS','credit',$4::bigint)`,
          [refundTx.rows[0].id,issuance.id,userAccount.id,String(order.token_total)],
        );
        await client.query(
          "UPDATE public.ledger_transactions SET status='posted',posted_at=now() WHERE id=$1::uuid",
          [refundTx.rows[0].id],
        );
        await client.query(
          `UPDATE public.market_products SET stock_remaining=CASE WHEN stock_total IS NULL THEN stock_remaining ELSE LEAST(stock_total,stock_remaining+$2) END,
           updated_at=now() WHERE id=$1::uuid`,
          [order.product_id,order.quantity],
        );
        await client.query(
          `INSERT INTO public.user_notifications(user_id,notification_type,title,body,payload)
           VALUES($1::uuid,'market_order_cancelled','تم إلغاء الطلب','تم إلغاء الطلب وإعادة التوكنز إلى رصيدك.',$2::jsonb)`,
          [order.user_id,JSON.stringify({orderId:order.id,refund:order.token_total})],
        );
      }
      await client.query(
        `UPDATE public.market_orders SET status=$2,admin_note=COALESCE($3,admin_note),
         delivery_reference=COALESCE($4,delivery_reference),reviewed_by=$5::uuid,
         reviewed_at=COALESCE(reviewed_at,now()),
         delivered_at=CASE WHEN $2='delivered' THEN now() ELSE delivered_at END,
         updated_at=now() WHERE id=$1::uuid`,
        [order.id,next,note,deliveryReference,actor],
      );
      await client.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'market.order_status_changed','market_order',$2,$3::jsonb)`,
        [actor,order.id,JSON.stringify({from:order.status,to:next,deliveryReference})],
      );
      await client.query('COMMIT');
      return c.json({ success: true, status: next });
    } catch (error) {
      await client.query('ROLLBACK').catch(() => undefined);
      console.error('Market order review failed', error);
      return c.json({ error: 'market_order_review_failed' }, 500);
    } finally {
      client.release();
    }
  });





  routes.get('/api/v1/admin/finance/summary', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'reports.read'))return c.json({error:'forbidden'},403);
    const [topups,balances,subscriptions,market,prizes,ledger]=await Promise.all([
      pool.query(
        `SELECT count(*) FILTER(WHERE status='pending_review')::int AS pending_count,
          count(*) FILTER(WHERE status='approved')::int AS approved_count,
          COALESCE(sum(payable_amount_syp) FILTER(WHERE status='approved'),0)::text AS approved_syp,
          COALESCE(sum(tokens_to_credit) FILTER(WHERE status='approved' AND credit_unit_code='TOKENS'),0)::text AS approved_tokens
         FROM public.token_topup_orders`,
      ),
      pool.query(
        `SELECT unit_code,COALESCE(sum(balance),0)::text AS total_balance
         FROM public.ledger_account_balances WHERE account_kind='user'
         GROUP BY unit_code`,
      ),
      pool.query(
        `SELECT count(*) FILTER(WHERE status='active' AND ends_at>now())::int AS active_count,
          COALESCE(sum(token_cost) FILTER(WHERE status IN ('active','expired','cancelled')),0)::text AS token_value
         FROM public.user_subscriptions`,
      ),
      pool.query(
        `SELECT count(*) FILTER(WHERE status='pending_review')::int AS pending_count,
          count(*) FILTER(WHERE status='delivered')::int AS delivered_count,
          COALESCE(sum(token_total) FILTER(WHERE status<>'cancelled'),0)::text AS tokens_spent
         FROM public.market_orders`,
      ),
      pool.query(
        `SELECT count(*) FILTER(WHERE c.status IN ('pending_review','approved','ready_for_delivery'))::int AS pending_claims,
          COALESCE(sum(c.prize_value) FILTER(WHERE c.prize_type='CASH_REWARD' AND c.status IN ('pending_review','approved','ready_for_delivery')),0)::text AS cash_claims_value,
          COALESCE(sum(i.unit_cost_syp * 1) FILTER(WHERE c.status='delivered' AND i.funding_source IN ('admin','shared')),0)::text AS delivered_unit_cost_total
         FROM public.wheel_prize_claims c
         LEFT JOIN public.wheel_prize_inventory i ON i.id=c.inventory_id`,
      ),
      pool.query(
        `SELECT unit_code,transaction_type,count(*)::int AS transaction_count
         FROM public.ledger_transactions WHERE status='posted'
         GROUP BY unit_code,transaction_type ORDER BY unit_code,transaction_type`,
      ),
    ]);
    const balanceMap:Record<string,string>={};
    for(const row of balances.rows)balanceMap[row.unit_code]=row.total_balance;
    return c.json({
      cashInflow:{approvedTopupsSyp:topups.rows[0]?.approved_syp??'0',approvedTopupCount:topups.rows[0]?.approved_count??0,pendingTopupCount:topups.rows[0]?.pending_count??0},
      tokenEconomy:{tokensIssuedFromTopups:topups.rows[0]?.approved_tokens??'0',outstandingTokens:balanceMap.TOKENS??'0',outstandingPoints:balanceMap.POINTS??'0',outstandingWalletSyp:balanceMap.WALLET??'0'},
      subscriptions:{activeCount:subscriptions.rows[0]?.active_count??0,tokenValue:subscriptions.rows[0]?.token_value??'0'},
      marketplace:{pendingOrders:market.rows[0]?.pending_count??0,deliveredOrders:market.rows[0]?.delivered_count??0,tokensSpent:market.rows[0]?.tokens_spent??'0'},
      prizes:{pendingClaims:prizes.rows[0]?.pending_claims??0,pendingCashClaimsSyp:prizes.rows[0]?.cash_claims_value??'0',deliveredAdminUnitCostSyp:prizes.rows[0]?.delivered_unit_cost_total??'0'},
      ledgerActivity:ledger.rows,
      accountingNote:'هذه مؤشرات تدفق وأرصدة داخلية. لا تمثل صافي الربح؛ لا توجد بعد محاسبة مكتملة للرعايات والتكاليف التشغيلية والضرائب ورسوم التحويل.',
    });
  });

  // Admin user directory and account status controls.
  routes.get('/api/v1/admin/users', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'users.manage'))return c.json({error:'forbidden'},403);
    const q=(c.req.query('q')??'').trim().slice(0,100);
    const status=c.req.query('status')??null;
    const result=await pool.query(
      `SELECT u.id,u.phone_e164,u.status,u.profile_completed,u.created_at,
          p.username,p.display_name,p.first_name,p.last_name,
          COALESCE((SELECT b.balance::text FROM public.ledger_account_balances b
                    WHERE b.owner_user_id=u.id AND b.unit_code='TOKENS' LIMIT 1),'0') AS token_balance,
          COALESCE((SELECT b.balance::text FROM public.ledger_account_balances b
                    WHERE b.owner_user_id=u.id AND b.unit_code='POINTS' LIMIT 1),'0') AS points_balance
       FROM public.app_users u LEFT JOIN public.user_profiles p ON p.user_id=u.id
       WHERE ($1='' OR u.phone_e164 ILIKE '%'||$1||'%' OR COALESCE(p.display_name,'') ILIKE '%'||$1||'%' OR COALESCE(p.username,'') ILIKE '%'||$1||'%')
         AND ($2::text IS NULL OR u.status=$2)
       ORDER BY u.created_at DESC LIMIT 100`,
      [q,status],
    );
    return c.json({users:result.rows});
  });

  routes.post('/api/v1/admin/users/:id/reset-password', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor = await adminId(c, jwks, issuer);
    if (!actor) return c.json({ error: 'unauthorized' }, 401);
    const owner = await pool.query(
      `SELECT 1 FROM public.admin_user_roles ur
       JOIN public.admin_roles r ON r.id=ur.role_id
       WHERE ur.user_id=$1::uuid AND r.code='super_admin' LIMIT 1`,
      [actor],
    );
    if (!owner.rowCount) return c.json({ error: 'forbidden' }, 403);
    const userId = c.req.param('id');
    if (!/^[0-9a-f-]{36}$/i.test(userId)) return c.json({ error: 'validation_error' }, 400);
    const body = await c.req.json().catch(() => null) as { password?: unknown; reason?: unknown } | null;
    const password = body?.password;
    const reason = typeof body?.reason === 'string' ? body.reason.trim() : '';
    if (typeof password !== 'string' || password.length < 10 || password.length > 128 ||
        reason.length < 3 || reason.length > 500) {
      return c.json({ error: 'validation_error', message: 'كلمة المرور يجب ألا تقل عن 10 أحرف، وسبب التغيير مطلوب.' }, 400);
    }
    const credentials = await makePassword(password);
    const client = await pool.connect();
    try {
      await client.query('BEGIN');
      const target = await client.query(
        'SELECT id FROM public.app_users WHERE id=$1::uuid FOR UPDATE',
        [userId],
      );
      if (!target.rowCount) {
        await client.query('ROLLBACK');
        return c.json({ error: 'user_not_found' }, 404);
      }
      await client.query(
        'UPDATE public.app_users SET password_salt=$2,password_hash=$3,updated_at=now() WHERE id=$1::uuid',
        [userId, credentials.salt, credentials.hash],
      );
      const revoked = await client.query(
        'UPDATE public.app_user_sessions SET revoked_at=now() WHERE user_id=$1::uuid AND revoked_at IS NULL RETURNING id',
        [userId],
      );
      await client.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'users.password_reset','app_user',$2,$3::jsonb)`,
        [actor, userId, JSON.stringify({ reason, revokedSessions: revoked.rowCount ?? 0 })],
      );
      await client.query('COMMIT');
      return c.json({ success: true, revokedSessions: revoked.rowCount ?? 0 });
    } catch (error) {
      await client.query('ROLLBACK').catch(() => undefined);
      console.error('Admin password reset failed', error);
      return c.json({ error: 'password_reset_failed' }, 500);
    } finally {
      client.release();
    }
  });

  routes.post('/api/v1/admin/users/:id/status', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'users.manage'))return c.json({error:'forbidden'},403);
    if(!/^[0-9a-f-]{36}$/i.test(c.req.param('id')))return c.json({error:'validation_error'},400);
    const body=await c.req.json().catch(()=>null) as any;
    const status=String(body?.status??'');
    const reason=typeof body?.reason==='string'?body.reason.trim():'';
    if(!['active','restricted','suspended','closed'].includes(status)||reason.length<3||reason.length>500)return c.json({error:'validation_error'},400);
    const result=await pool.query(
      'UPDATE public.app_users SET status=$2,updated_at=now() WHERE id=$1::uuid RETURNING id,status',
      [c.req.param('id'),status],
    );
    if(!result.rowCount)return c.json({error:'user_not_found'},404);
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'users.status_changed','app_user',$2,$3::jsonb)`,
      [actor,c.req.param('id'),JSON.stringify({status,reason})],
    );
    return c.json({user:result.rows[0]});
  });

  // Admin content studio for contests, quizzes, tasks and gifts.
  routes.get('/api/v1/admin/activities', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'content.manage'))return c.json({error:'forbidden'},403);
    const [contests,quizzes,tasks,gifts]=await Promise.all([
      pool.query('SELECT * FROM public.contests ORDER BY created_at DESC LIMIT 200'),
      pool.query('SELECT q.*, (SELECT count(*)::int FROM public.quiz_questions x WHERE x.campaign_id=q.id) AS question_count FROM public.quiz_campaigns q ORDER BY q.created_at DESC LIMIT 200'),
      pool.query('SELECT * FROM public.reward_tasks ORDER BY created_at DESC LIMIT 200'),
      pool.query('SELECT * FROM public.gift_catalog ORDER BY sort_order,title'),
    ]);
    return c.json({contests:contests.rows,quizzes:quizzes.rows,tasks:tasks.rows,gifts:gifts.rows});
  });

  routes.post('/api/v1/admin/contests', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'content.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as any;
    const title=typeof body?.title==='string'?body.title.trim():'';
    const description=typeof body?.description==='string'?body.description.trim():null;
    const status=String(body?.status??'draft');
    const starts=body?.startsAt?Date.parse(String(body.startsAt)):null;
    const ends=body?.endsAt?Date.parse(String(body.endsAt)):null;
    if(!title||title.length>160||(description&&description.length>2000)||
       !['draft','scheduled','active','closed','drawn','archived'].includes(status)||
       (starts!==null&&!Number.isFinite(starts))||(ends!==null&&!Number.isFinite(ends))||
       (starts!==null&&ends!==null&&ends<=starts))return c.json({error:'validation_error'},400);
    const result=await pool.query(
      `INSERT INTO public.contests(title,description,status,starts_at,ends_at,rules,created_by)
       VALUES($1,$2,$3,$4::timestamptz,$5::timestamptz,$6::jsonb,$7::uuid)
       RETURNING id,title,description,status,starts_at,ends_at`,
      [title,description,status,starts===null?null:new Date(starts).toISOString(),ends===null?null:new Date(ends).toISOString(),JSON.stringify(body?.rules??{}),actor],
    );
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'content.contest_created','contest',$2,$3::jsonb)`,
      [actor,result.rows[0].id,JSON.stringify({title,status})],
    );
    return c.json({contest:result.rows[0]},201);
  });

  routes.put('/api/v1/admin/contests/:id/status', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'content.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as any;
    const status=String(body?.status??'');
    if(!/^[0-9a-f-]{36}$/i.test(c.req.param('id'))||!['draft','scheduled','active','closed','drawn','archived'].includes(status))return c.json({error:'validation_error'},400);
    const result=await pool.query('UPDATE public.contests SET status=$2 WHERE id=$1::uuid RETURNING id,status',[c.req.param('id'),status]);
    if(!result.rowCount)return c.json({error:'contest_not_found'},404);
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'content.contest_status_changed','contest',$2,$3::jsonb)`,
      [actor,c.req.param('id'),JSON.stringify({status})],
    );
    return c.json({contest:result.rows[0]});
  });

  routes.post('/api/v1/admin/quizzes', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'content.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as any;
    const title=typeof body?.title==='string'?body.title.trim():'';
    const description=typeof body?.description==='string'?body.description.trim():null;
    const status=String(body?.status??'draft');
    const reward=body?.pointsReward===undefined?0:positiveInt(body.pointsReward)??(Number(body.pointsReward)===0?0:null);
    const starts=body?.startsAt?Date.parse(String(body.startsAt)):null;
    const ends=body?.endsAt?Date.parse(String(body.endsAt)):null;
    const questions=body?.questions;
    if(!title||title.length>160||(description&&description.length>2000)||
       !['draft','scheduled','active','closed','archived'].includes(status)||reward===null||
       (starts!==null&&!Number.isFinite(starts))||(ends!==null&&!Number.isFinite(ends))||
       (starts!==null&&ends!==null&&ends<=starts)||!Array.isArray(questions)||questions.length<1||questions.length>50||
       questions.some((q:any)=>typeof q?.questionText!=='string'||!q.questionText.trim()||q.questionText.length>1000||
         !Array.isArray(q.options)||q.options.length<2||q.options.length>6||
         q.options.some((x:any)=>typeof x!=='string'||!x.trim()||x.length>300)||
         !Number.isInteger(q.correctOptionIndex)||q.correctOptionIndex<0||q.correctOptionIndex>=q.options.length)){
      return c.json({error:'validation_error'},400);
    }
    const client=await pool.connect();
    try{
      await client.query('BEGIN');
      const campaign=await client.query(
        `INSERT INTO public.quiz_campaigns(title,description,status,starts_at,ends_at,points_reward,created_by)
         VALUES($1,$2,$3,$4::timestamptz,$5::timestamptz,$6::bigint,$7::uuid)
         RETURNING id,title,status,points_reward::text`,
        [title,description,status,starts===null?null:new Date(starts).toISOString(),ends===null?null:new Date(ends).toISOString(),String(reward),actor],
      );
      for(let index=0;index<questions.length;index++){
        const q=questions[index];
        await client.query(
          `INSERT INTO public.quiz_questions(campaign_id,question_text,options,correct_option_index,sort_order)
           VALUES($1::uuid,$2,$3::jsonb,$4,$5)`,
          [campaign.rows[0].id,q.questionText.trim(),JSON.stringify(q.options),q.correctOptionIndex,index],
        );
      }
      await client.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'content.quiz_created','quiz_campaign',$2,$3::jsonb)`,
        [actor,campaign.rows[0].id,JSON.stringify({title,questionCount:questions.length,status})],
      );
      await client.query('COMMIT');
      return c.json({campaign:campaign.rows[0],questionCount:questions.length},201);
    }catch(error){
      await client.query('ROLLBACK').catch(()=>undefined);
      console.error('Quiz campaign creation failed',error);return c.json({error:'quiz_create_failed'},500);
    }finally{client.release();}
  });

  routes.put('/api/v1/admin/quizzes/:id/status', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'content.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as any;
    const status=String(body?.status??'');
    if(!/^[0-9a-f-]{36}$/i.test(c.req.param('id'))||!['draft','scheduled','active','closed','archived'].includes(status))return c.json({error:'validation_error'},400);
    const result=await pool.query('UPDATE public.quiz_campaigns SET status=$2 WHERE id=$1::uuid RETURNING id,status',[c.req.param('id'),status]);
    if(!result.rowCount)return c.json({error:'quiz_not_found'},404);
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'content.quiz_status_changed','quiz_campaign',$2,$3::jsonb)`,
      [actor,c.req.param('id'),JSON.stringify({status})],
    );
    return c.json({campaign:result.rows[0]});
  });

  routes.post('/api/v1/admin/tasks', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'content.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as any;
    const code=typeof body?.code==='string'?body.code.trim().toLowerCase():'';
    const title=typeof body?.title==='string'?body.title.trim():'';
    const description=typeof body?.description==='string'?body.description.trim():null;
    const taskType=String(body?.taskType??'');
    const target=positiveInt(body?.targetValue);
    const reward=body?.rewardPoints===undefined?0:positiveInt(body.rewardPoints)??(Number(body.rewardPoints)===0?0:null);
    const active=body?.isActive;
    if(!/^[a-z0-9][a-z0-9_-]{1,59}$/.test(code)||!title||title.length>140||(description&&description.length>1000)||
       !['profile_complete','qualified_referrals','quiz_completed','contest_entries','market_delivered'].includes(taskType)||
       !target||reward===null||typeof active!=='boolean')return c.json({error:'validation_error'},400);
    try{
      const result=await pool.query(
        `INSERT INTO public.reward_tasks(code,title,description,task_type,target_value,reward_points,is_active)
         VALUES($1,$2,$3,$4,$5::bigint,$6::bigint,$7)
         RETURNING id,code,title,task_type,target_value::text,reward_points::text,is_active`,
        [code,title,description,taskType,target.toString(),String(reward),active],
      );
      await pool.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'content.task_created','reward_task',$2,$3::jsonb)`,
        [actor,result.rows[0].id,JSON.stringify({code,taskType,rewardPoints:String(reward),active})],
      );
      return c.json({task:result.rows[0]},201);
    }catch(error){
      if((error as {code?:string})?.code==='23505')return c.json({error:'task_code_exists'},409);
      console.error('Task creation failed',error);return c.json({error:'task_create_failed'},500);
    }
  });

  routes.put('/api/v1/admin/tasks/:id', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'content.manage'))return c.json({error:'forbidden'},403);
    if(!/^[0-9a-f-]{36}$/i.test(c.req.param('id')))return c.json({error:'validation_error'},400);
    const body=await c.req.json().catch(()=>null) as any;
    if(typeof body?.isActive!=='boolean')return c.json({error:'validation_error'},400);
    const result=await pool.query('UPDATE public.reward_tasks SET is_active=$2 WHERE id=$1::uuid RETURNING id,is_active',[c.req.param('id'),body.isActive]);
    if(!result.rowCount)return c.json({error:'task_not_found'},404);
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'content.task_status_changed','reward_task',$2,$3::jsonb)`,
      [actor,c.req.param('id'),JSON.stringify({isActive:body.isActive})],
    );
    return c.json({task:result.rows[0]});
  });

  routes.post('/api/v1/admin/gifts', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'content.manage'))return c.json({error:'forbidden'},403);
    const body=await c.req.json().catch(()=>null) as any;
    const code=typeof body?.code==='string'?body.code.trim().toLowerCase():'';
    const title=typeof body?.title==='string'?body.title.trim():'';
    const iconKey=typeof body?.iconKey==='string'?body.iconKey.trim():'';
    const cost=positiveInt(body?.tokenCost);
    const active=body?.isActive;
    if(!/^[a-z0-9][a-z0-9_-]{1,39}$/.test(code)||!title||title.length>80||!iconKey||iconKey.length>120||!cost||typeof active!=='boolean')return c.json({error:'validation_error'},400);
    try{
      const result=await pool.query(
        `INSERT INTO public.gift_catalog(code,title,icon_key,token_cost,is_active,sort_order)
         VALUES($1,$2,$3,$4::bigint,$5,100)
         RETURNING id,code,title,icon_key,token_cost::text,is_active`,
        [code,title,iconKey,cost.toString(),active],
      );
      await pool.query(
        `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'content.gift_created','gift_catalog',$2,$3::jsonb)`,
        [actor,result.rows[0].id,JSON.stringify({code,title,tokenCost:cost.toString(),active})],
      );
      return c.json({gift:result.rows[0]},201);
    }catch(error){
      if((error as {code?:string})?.code==='23505')return c.json({error:'gift_code_exists'},409);
      console.error('Gift creation failed',error);return c.json({error:'gift_create_failed'},500);
    }
  });

  routes.put('/api/v1/admin/gifts/:id', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const actor=await adminId(c,jwks,issuer);
    if(!actor)return c.json({error:'unauthorized'},401);
    if(!await can(pool,actor,'content.manage'))return c.json({error:'forbidden'},403);
    if(!/^[0-9a-f-]{36}$/i.test(c.req.param('id')))return c.json({error:'validation_error'},400);
    const body=await c.req.json().catch(()=>null) as any;
    const title=typeof body?.title==='string'?body.title.trim():'';
    const iconKey=typeof body?.iconKey==='string'?body.iconKey.trim():'';
    const cost=positiveInt(body?.tokenCost);
    const active=body?.isActive;
    if(!title||title.length>80||!iconKey||iconKey.length>120||!cost||typeof active!=='boolean')return c.json({error:'validation_error'},400);
    const result=await pool.query(
      `UPDATE public.gift_catalog SET title=$2,icon_key=$3,token_cost=$4::bigint,is_active=$5
       WHERE id=$1::uuid RETURNING id,code,title,icon_key,token_cost::text,is_active`,
      [c.req.param('id'),title,iconKey,cost.toString(),active],
    );
    if(!result.rowCount)return c.json({error:'gift_not_found'},404);
    await pool.query(
      `INSERT INTO public.audit_logs(actor_user_id,action_code,target_type,target_id,metadata)
       VALUES($1::uuid,'content.gift_updated','gift_catalog',$2,$3::jsonb)`,
      [actor,c.req.param('id'),JSON.stringify({title,tokenCost:cost.toString(),active})],
    );
    return c.json({gift:result.rows[0]});
  });

  // Interactive contests, quizzes, tasks and room gifts.
  routes.get('/api/v1/activities', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId = await verifyCustomer(c,pool);
    if (!userId) return c.json({ error: 'unauthorized' }, 401);
    const [contests, quizzes, tasks, gifts, entries, attempts, progress] = await Promise.all([
      pool.query(`SELECT id,title,description,status,starts_at,ends_at,rules
        FROM public.contests WHERE status IN ('scheduled','active')
        ORDER BY starts_at NULLS LAST LIMIT 50`),
      pool.query(`SELECT q.id,q.title,q.description,q.status,q.starts_at,q.ends_at,q.points_reward::text,
          (SELECT count(*)::int FROM public.quiz_questions x WHERE x.campaign_id=q.id) AS question_count
        FROM public.quiz_campaigns q WHERE q.status IN ('scheduled','active')
        ORDER BY q.starts_at NULLS LAST LIMIT 50`),
      pool.query(`SELECT id,code,title,description,task_type,target_value::text,reward_points::text,
          starts_at,ends_at FROM public.reward_tasks WHERE is_active=true
          AND (starts_at IS NULL OR starts_at<=now()) AND (ends_at IS NULL OR ends_at>now())
          ORDER BY created_at DESC LIMIT 50`),
      pool.query(`SELECT code,title,icon_key,token_cost::text FROM public.gift_catalog
          WHERE is_active=true ORDER BY sort_order,title`),
      pool.query('SELECT contest_id,status FROM public.contest_entries WHERE user_id=$1::uuid',[userId]),
      pool.query('SELECT campaign_id,score,completed_at FROM public.quiz_attempts WHERE user_id=$1::uuid',[userId]),
      pool.query('SELECT task_id,progress_value::text,completed_at,reward_transaction_id,claimed_at FROM public.user_task_progress WHERE user_id=$1::uuid',[userId]),
    ]);
    return c.json({
      contests: contests.rows,
      quizzes: quizzes.rows.map((row:any) => ({...row,attempted:attempts.rows.some((a:any)=>a.campaign_id===row.id)})),
      tasks: tasks.rows.map((row:any) => {
        const p=progress.rows.find((x:any)=>x.task_id===row.id);
        return {...row,progress:p?.progress_value??'0',claimed:Boolean(p?.claimed_at)};
      }),
      gifts: gifts.rows,
      contestEntries: entries.rows,
      quizAttempts: attempts.rows,
    });
  });

  routes.get('/api/v1/quizzes/:id', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    if(!/^[0-9a-f-]{36}$/i.test(c.req.param('id')))return c.json({error:'validation_error'},400);
    const campaign=await pool.query(
      `SELECT id,title,description,status,starts_at,ends_at,points_reward::text
       FROM public.quiz_campaigns WHERE id=$1::uuid AND status='active'
         AND (starts_at IS NULL OR starts_at<=now()) AND (ends_at IS NULL OR ends_at>now())`,
      [c.req.param('id')],
    );
    if(!campaign.rowCount)return c.json({error:'quiz_unavailable'},404);
    const previous=await pool.query('SELECT score,completed_at FROM public.quiz_attempts WHERE campaign_id=$1::uuid AND user_id=$2::uuid',[c.req.param('id'),userId]);
    if(previous.rowCount)return c.json({campaign:campaign.rows[0],questions:[],attempt:previous.rows[0],alreadyAttempted:true});
    const questions=await pool.query(
      `SELECT id,question_text,options,sort_order FROM public.quiz_questions
       WHERE campaign_id=$1::uuid ORDER BY sort_order,id`,
      [c.req.param('id')],
    );
    return c.json({campaign:campaign.rows[0],questions:questions.rows,alreadyAttempted:false});
  });

  routes.post('/api/v1/quizzes/:id/attempt', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    if(!/^[0-9a-f-]{36}$/i.test(c.req.param('id')))return c.json({error:'validation_error'},400);
    const body=await c.req.json().catch(()=>null) as any;
    if(!Array.isArray(body?.answers)||body.answers.length<1||body.answers.length>100)return c.json({error:'validation_error'},400);
    const client=await pool.connect();
    try{
      await client.query('BEGIN');
      const campaign=await client.query(
        `SELECT id,title,points_reward,status,starts_at,ends_at FROM public.quiz_campaigns
         WHERE id=$1::uuid FOR UPDATE`,[c.req.param('id')],
      );
      const q=campaign.rows[0];
      if(!q||q.status!=='active'||(q.starts_at&&new Date(q.starts_at)>new Date())||(q.ends_at&&new Date(q.ends_at)<=new Date())){
        await client.query('ROLLBACK');return c.json({error:'quiz_unavailable'},409);
      }
      const questions=await client.query(
        'SELECT id,correct_option_index FROM public.quiz_questions WHERE campaign_id=$1::uuid ORDER BY sort_order,id',
        [q.id],
      );
      if(questions.rowCount===0||body.answers.length!==questions.rowCount){
        await client.query('ROLLBACK');return c.json({error:'answer_count_mismatch'},400);
      }
      const answers=new Map<string,number>();
      for(const answer of body.answers){
        if(typeof answer?.questionId!=='string'||!Number.isInteger(answer?.optionIndex)||answers.has(answer.questionId)){
          await client.query('ROLLBACK');return c.json({error:'invalid_answers'},400);
        }
        answers.set(answer.questionId,answer.optionIndex);
      }
      if(questions.rows.some((row:any)=>!answers.has(row.id))){
        await client.query('ROLLBACK');return c.json({error:'missing_answer'},400);
      }
      const score=questions.rows.reduce((sum:number,row:any)=>sum+(answers.get(row.id)===Number(row.correct_option_index)?1:0),0);
      const attempt=await client.query(
        `INSERT INTO public.quiz_attempts(campaign_id,user_id,score,answers)
         VALUES($1::uuid,$2::uuid,$3,$4::jsonb) RETURNING id,score,completed_at`,
        [q.id,userId,score,JSON.stringify([...answers.entries()].map(([questionId,optionIndex])=>({questionId,optionIndex})))],
      );
      const points=(BigInt(String(q.points_reward))*BigInt(score))/BigInt(questions.rowCount);
      if(points>0n){
        await client.query(
          `INSERT INTO public.ledger_accounts(owner_user_id,unit_code,account_kind)
           VALUES($1::uuid,'POINTS','user')
           ON CONFLICT(owner_user_id,unit_code) WHERE owner_user_id IS NOT NULL DO NOTHING`,[userId],
        );
        const accounts=await client.query(
          `SELECT id,account_kind FROM public.ledger_accounts WHERE unit_code='POINTS' AND
           ((owner_user_id=$1::uuid AND account_kind='user') OR (account_code='points_issuance' AND account_kind='system')) FOR UPDATE`,[userId],
        );
        const userAccount=accounts.rows.find((x:any)=>x.account_kind==='user');
        const issuance=accounts.rows.find((x:any)=>x.account_kind==='system');
        if(!userAccount||!issuance)throw new Error('points_ledger_accounts_missing');
        const tx=await client.query(
          `INSERT INTO public.ledger_transactions
           (unit_code,transaction_type,source_type,source_id,idempotency_key,status,actor_customer_user_id,metadata)
           VALUES('POINTS','quiz_reward','quiz_attempt',$1,$2,'draft',$3::uuid,$4::jsonb) RETURNING id`,
          [attempt.rows[0].id,`quiz-reward:${attempt.rows[0].id}`,userId,JSON.stringify({campaignId:q.id,score,total:questions.rowCount})],
        );
        await client.query(
          `INSERT INTO public.ledger_entries(transaction_id,account_id,unit_code,side,amount)
           VALUES($1::uuid,$2::uuid,'POINTS','debit',$4::bigint),($1::uuid,$3::uuid,'POINTS','credit',$4::bigint)`,
          [tx.rows[0].id,issuance.id,userAccount.id,points.toString()],
        );
        await client.query("UPDATE public.ledger_transactions SET status='posted',posted_at=now() WHERE id=$1::uuid",[tx.rows[0].id]);
      }
      await client.query('COMMIT');
      return c.json({success:true,attempt:attempt.rows[0],score,totalQuestions:questions.rowCount,pointsAwarded:points.toString()});
    }catch(error){
      await client.query('ROLLBACK').catch(()=>undefined);
      if((error as {code?:string})?.code==='23505')return c.json({error:'quiz_already_attempted'},409);
      console.error('Quiz attempt failed',error);return c.json({error:'quiz_attempt_failed'},500);
    }finally{client.release();}
  });

  routes.post('/api/v1/contests/:id/enter', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    if(!/^[0-9a-f-]{36}$/i.test(c.req.param('id')))return c.json({error:'validation_error'},400);
    const contest=await pool.query(
      `SELECT id,status,starts_at,ends_at FROM public.contests WHERE id=$1::uuid`,
      [c.req.param('id')],
    );
    const row=contest.rows[0];
    if(!row||row.status!=='active'||(row.starts_at&&new Date(row.starts_at)>new Date())||(row.ends_at&&new Date(row.ends_at)<=new Date())){
      return c.json({error:'contest_unavailable'},409);
    }
    try{
      const result=await pool.query(
        `INSERT INTO public.contest_entries(contest_id,user_id,entry_data)
         VALUES($1::uuid,$2::uuid,'{}'::jsonb)
         ON CONFLICT(contest_id,user_id) DO NOTHING
         RETURNING id,status,created_at`,
        [row.id,userId],
      );
      if(result.rowCount)return c.json({success:true,entry:result.rows[0]},201);
      const existing=await pool.query('SELECT id,status,created_at FROM public.contest_entries WHERE contest_id=$1::uuid AND user_id=$2::uuid',[row.id,userId]);
      return c.json({success:true,entry:existing.rows[0],replayed:true});
    }catch(error){console.error('Contest entry failed',error);return c.json({error:'contest_entry_failed'},500);}
  });

  routes.post('/api/v1/tasks/:id/claim', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    if(!/^[0-9a-f-]{36}$/i.test(c.req.param('id')))return c.json({error:'validation_error'},400);
    const client=await pool.connect();
    try{
      await client.query('BEGIN');
      const taskResult=await client.query(
        `SELECT * FROM public.reward_tasks WHERE id=$1::uuid AND is_active=true
         AND (starts_at IS NULL OR starts_at<=now()) AND (ends_at IS NULL OR ends_at>now()) FOR UPDATE`,
        [c.req.param('id')],
      );
      const task=taskResult.rows[0];
      if(!task){await client.query('ROLLBACK');return c.json({error:'task_unavailable'},404);}
      let progress=0n;
      const type=String(task.task_type);
      if(type==='profile_complete'){
        const r=await client.query('SELECT profile_completed FROM public.app_users WHERE id=$1::uuid',[userId]);
        progress=r.rows[0]?.profile_completed===true?1n:0n;
      }else if(type==='qualified_referrals'){
        const r=await client.query("SELECT count(*)::text AS count FROM public.referrals WHERE referrer_user_id=$1::uuid AND status='qualified'",[userId]);
        progress=BigInt(r.rows[0]?.count??'0');
      }else if(type==='quiz_completed'){
        const r=await client.query('SELECT count(*)::text AS count FROM public.quiz_attempts WHERE user_id=$1::uuid',[userId]);
        progress=BigInt(r.rows[0]?.count??'0');
      }else if(type==='contest_entries'){
        const r=await client.query("SELECT count(*)::text AS count FROM public.contest_entries WHERE user_id=$1::uuid AND status='valid'",[userId]);
        progress=BigInt(r.rows[0]?.count??'0');
      }else if(type==='market_delivered'){
        const r=await client.query("SELECT count(*)::text AS count FROM public.market_orders WHERE user_id=$1::uuid AND status='delivered'",[userId]);
        progress=BigInt(r.rows[0]?.count??'0');
      }
      const target=BigInt(String(task.target_value));
      const existing=await client.query('SELECT id,reward_transaction_id,claimed_at FROM public.user_task_progress WHERE task_id=$1::uuid AND user_id=$2::uuid FOR UPDATE',[task.id,userId]);
      if(existing.rows[0]?.claimed_at){
        await client.query('ROLLBACK');return c.json({error:'task_already_claimed'},409);
      }
      if(progress<target){
        await client.query('ROLLBACK');return c.json({error:'task_not_completed',progress:progress.toString(),target:target.toString()},409);
      }
      let progressId=existing.rows[0]?.id;
      if(!progressId){
        const ins=await client.query(
          `INSERT INTO public.user_task_progress(task_id,user_id,progress_value,completed_at)
           VALUES($1::uuid,$2::uuid,$3::bigint,now()) RETURNING id`,
          [task.id,userId,progress.toString()],
        );
        progressId=ins.rows[0].id;
      }else{
        await client.query('UPDATE public.user_task_progress SET progress_value=$3::bigint,completed_at=now(),updated_at=now() WHERE id=$1::uuid AND user_id=$2::uuid',[progressId,userId,progress.toString()]);
      }
      const reward=BigInt(String(task.reward_points));
      let transactionId=null;
      if(reward>0n){
        await client.query(
          `INSERT INTO public.ledger_accounts(owner_user_id,unit_code,account_kind)
           VALUES($1::uuid,'POINTS','user')
           ON CONFLICT(owner_user_id,unit_code) WHERE owner_user_id IS NOT NULL DO NOTHING`,[userId],
        );
        const accounts=await client.query(
          `SELECT id,account_kind FROM public.ledger_accounts WHERE unit_code='POINTS' AND
           ((owner_user_id=$1::uuid AND account_kind='user') OR (account_code='points_issuance' AND account_kind='system')) FOR UPDATE`,[userId],
        );
        const userAccount=accounts.rows.find((x:any)=>x.account_kind==='user');
        const issuance=accounts.rows.find((x:any)=>x.account_kind==='system');
        if(!userAccount||!issuance)throw new Error('task_points_accounts_missing');
        const tx=await client.query(
          `INSERT INTO public.ledger_transactions
           (unit_code,transaction_type,source_type,source_id,idempotency_key,status,actor_customer_user_id,metadata)
           VALUES('POINTS','task_reward','task_progress',$1,$2,'draft',$3::uuid,$4::jsonb) RETURNING id`,
          [progressId,`task-reward:${progressId}`,userId,JSON.stringify({taskId:task.id,taskCode:task.code})],
        );
        transactionId=tx.rows[0].id;
        await client.query(
          `INSERT INTO public.ledger_entries(transaction_id,account_id,unit_code,side,amount)
           VALUES($1::uuid,$2::uuid,'POINTS','debit',$4::bigint),($1::uuid,$3::uuid,'POINTS','credit',$4::bigint)`,
          [transactionId,issuance.id,userAccount.id,reward.toString()],
        );
        await client.query("UPDATE public.ledger_transactions SET status='posted',posted_at=now() WHERE id=$1::uuid",[transactionId]);
      }
      await client.query('UPDATE public.user_task_progress SET reward_transaction_id=$2::uuid,claimed_at=now(),completed_at=now(),updated_at=now() WHERE id=$1::uuid',[progressId,transactionId]);
      await client.query('COMMIT');
      return c.json({success:true,progress:progress.toString(),rewardPoints:reward.toString(),transactionId});
    }catch(error){
      await client.query('ROLLBACK').catch(()=>undefined);
      console.error('Task reward claim failed',error);return c.json({error:'task_claim_failed'},500);
    }finally{client.release();}
  });

  routes.post('/api/v1/live-room/gifts', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const userId=await verifyCustomer(c,pool);
    if(!userId)return c.json({error:'unauthorized'},401);
    const body=await c.req.json().catch(()=>null) as any;
    const code=typeof body?.giftCode==='string'?body.giftCode.trim():'';
    const quantity=Number(body?.quantity??1);
    const idempotencyKey=typeof body?.idempotencyKey==='string'?body.idempotencyKey.trim():'';
    if(!/^[a-z0-9_-]{2,40}$/.test(code)||!Number.isInteger(quantity)||quantity<1||quantity>100||idempotencyKey.length<8||idempotencyKey.length>160)return c.json({error:'validation_error'},400);
    const client=await pool.connect();
    try{
      await client.query('BEGIN');
      const replay=await client.query(
        'SELECT id,quantity,total_tokens::text,created_at FROM public.live_room_gifts WHERE sender_user_id=$1::uuid AND idempotency_key=$2',
        [userId,idempotencyKey],
      );
      if(replay.rowCount){
        await client.query('ROLLBACK');
        return c.json({success:true,gift:replay.rows[0],replayed:true});
      }
      const room=await client.query("SELECT id,status,allow_gifts FROM public.live_rooms WHERE code='main' FOR UPDATE");
      if(!room.rows[0]||room.rows[0].status!=='live'||room.rows[0].allow_gifts!==true){
        await client.query('ROLLBACK');return c.json({error:'gifts_unavailable'},409);
      }
      const gift=await client.query('SELECT id,title,token_cost FROM public.gift_catalog WHERE code=$1 AND is_active=true',[code]);
      if(!gift.rows[0]){await client.query('ROLLBACK');return c.json({error:'gift_unavailable'},404);}
      const total=BigInt(String(gift.rows[0].token_cost))*BigInt(quantity);
      await client.query(
        `INSERT INTO public.ledger_accounts(owner_user_id,unit_code,account_kind)
         VALUES($1::uuid,'TOKENS','user')
         ON CONFLICT(owner_user_id,unit_code) WHERE owner_user_id IS NOT NULL DO NOTHING`,[userId],
      );
      const accounts=await client.query(
        `SELECT id,account_kind FROM public.ledger_accounts WHERE unit_code='TOKENS' AND
         ((owner_user_id=$1::uuid AND account_kind='user') OR (account_code='tokens_issuance' AND account_kind='system')) FOR UPDATE`,[userId],
      );
      const userAccount=accounts.rows.find((x:any)=>x.account_kind==='user');
      const issuance=accounts.rows.find((x:any)=>x.account_kind==='system');
      if(!userAccount||!issuance)throw new Error('gift_ledger_accounts_missing');
      const balance=await client.query('SELECT balance::text FROM public.ledger_account_balances WHERE account_id=$1::uuid',[userAccount.id]);
      if(BigInt(balance.rows[0]?.balance??'0')<total){await client.query('ROLLBACK');return c.json({error:'insufficient_tokens'},409);}
      const giftId=randomUUID();
      const tx=await client.query(
        `INSERT INTO public.ledger_transactions
         (unit_code,transaction_type,source_type,source_id,idempotency_key,status,actor_customer_user_id,metadata)
         VALUES('TOKENS','live_gift_send','live_room_gift',$1,$2,'draft',$3::uuid,$4::jsonb) RETURNING id`,
        [giftId,`live-gift:${giftId}`,userId,JSON.stringify({giftCode:code,quantity})],
      );
      await client.query(
        `INSERT INTO public.ledger_entries(transaction_id,account_id,unit_code,side,amount)
         VALUES($1::uuid,$2::uuid,'TOKENS','debit',$4::bigint),($1::uuid,$3::uuid,'TOKENS','credit',$4::bigint)`,
        [tx.rows[0].id,userAccount.id,issuance.id,total.toString()],
      );
      await client.query("UPDATE public.ledger_transactions SET status='posted',posted_at=now() WHERE id=$1::uuid",[tx.rows[0].id]);
      const result=await client.query(
        `INSERT INTO public.live_room_gifts(room_id,sender_user_id,gift_id,quantity,total_tokens,ledger_transaction_id,idempotency_key)
         VALUES($1::uuid,$2::uuid,$3::uuid,$4,$5::bigint,$6::uuid,$7)
         RETURNING id,quantity,total_tokens::text,created_at`,
        [room.rows[0].id,userId,gift.rows[0].id,quantity,total.toString(),tx.rows[0].id,idempotencyKey],
      );
      await client.query('COMMIT');
      return c.json({success:true,gift:result.rows[0],giftTitle:gift.rows[0].title},201);
    }catch(error){
      await client.query('ROLLBACK').catch(()=>undefined);
      console.error('Live room gift failed',error);return c.json({error:'gift_send_failed'},500);
    }finally{client.release();}
  });

  return routes;
}
