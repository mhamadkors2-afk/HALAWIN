import { createHmac, randomBytes, randomUUID, scrypt as scryptCallback, timingSafeEqual } from 'node:crypto';
import { Hono, type Context } from 'hono';
import { SignJWT, jwtVerify, type JWTPayload, type JWTVerifyGetKey } from 'jose';
import type { Pool } from 'pg';

const ISSUER = 'halawin-customer-auth';
const AUDIENCE = 'halawin-mobile';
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

async function adminId(c: Context, jwks: ReturnType<typeof import('jose').createRemoteJWKSet> | null, issuer?: string) {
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

export function createCustomerRoutes(pool: Pool | null, jwks: ReturnType<typeof import('jose').createRemoteJWKSet> | null, issuer?: string) {
  const routes = new Hono();

  routes.post('/api/v1/auth/register', async (c) => {
    if (!pool) return c.json({ error: 'service_not_configured' }, 503);
    const body = await c.req.json().catch(() => null) as { phone?: unknown; password?: unknown } | null;
    const phone = normalizeSyrianPhone(body?.phone);
    const password = body?.password;
    if (!phone || typeof password !== 'string' || password.length < 10 || password.length > 128) {
      return c.json({ error: 'validation_error', message: 'أدخل رقم هاتف سوري صحيحاً وكلمة مرور من 10 أحرف على الأقل.' }, 400);
    }
    if (!await rateAllowed(pool, phone, 'register')) return c.json({ error: 'rate_limited' }, 429);
    const credentials = await makePassword(password);
    try {
      const result = await pool.query(
        'INSERT INTO public.app_users(phone_e164,password_salt,password_hash) VALUES($1,$2,$3) RETURNING id',
        [phone, credentials.salt, credentials.hash],
      );
      await pool.query(
        `INSERT INTO public.audit_logs(actor_customer_user_id,action_code,target_type,target_id,metadata)
         VALUES($1::uuid,'customer.registered','app_user',$1,$2::jsonb)`,
        [result.rows[0].id,JSON.stringify({phone})],
      );
      const session = await issueSession(pool, result.rows[0].id);
      return c.json({ token: session.token, expiresAt: session.expiresAt,
        user: { id: result.rows[0].id, phone, profileCompleted: false } }, 201);
    } catch (error) {
      if ((error as { code?: string })?.code === '23505') return c.json({ error: 'phone_already_registered' }, 409);
      console.error('Phone registration failed', error);
      return c.json({ error: 'registration_failed' }, 500);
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
              p.first_name,p.middle_name,p.last_name,p.birth_date,p.gender,p.display_name
       FROM public.app_users u LEFT JOIN public.user_profiles p ON p.user_id=u.id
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
      return c.json({ success: true, profile: { displayName, birthDate: birth, gender } });
    } catch (error) {
      await client.query('ROLLBACK').catch(() => undefined);
      console.error('Onboarding failed', error);
      return c.json({ error: 'onboarding_failed' }, 500);
    } finally { client.release(); }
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
    const body = await c.req.json().catch(() => null) as {
      mode?: unknown; amountSyp?: unknown; tokens?: unknown; transferReference?: unknown; note?: unknown;
    } | null;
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
    let creditUnit = 'TOKENS';
    let walletAmount = 0n;
    if (body?.mode === 'tokens') {
      tokens = positiveInt(body.tokens);
      if (tokens) amount = tokens * price;
    } else if (body?.mode === 'amount') {
      amount = positiveInt(body.amountSyp);
      if (amount) {
        creditUnit = 'WALLET';
        walletAmount = amount;
        tokens = 0n;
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
         typeof body.note==='string'?body.note:null,creditUnit,walletAmount.toString()],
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
    const body = await c.req.json().catch(() => null) as { decision?: unknown; note?: unknown } | null;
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

  return routes;
}
