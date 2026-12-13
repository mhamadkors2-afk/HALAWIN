import { serve } from '@hono/node-server';
import { Hono } from 'hono';
import { Pool } from 'pg';

const app = new Hono();
const port = Number(process.env.PORT ?? 8787);
const databaseUrl = process.env.DATABASE_URL;

const pool = databaseUrl
  ? new Pool({
      connectionString: databaseUrl,
      max: 5,
      idleTimeoutMillis: 10_000,
      connectionTimeoutMillis: 5_000,
      ssl: { rejectUnauthorized: true },
    })
  : null;

app.get('/health', (c) => c.json({
  service: 'halawin-api',
  status: 'ok',
  databaseConfigured: Boolean(databaseUrl),
}));

app.get('/health/database', async (c) => {
  if (!pool) {
    return c.json({ status: 'not_configured' }, 503);
  }

  try {
    await pool.query('select 1');
    return c.json({ status: 'ok' });
  } catch {
    return c.json({ status: 'unavailable' }, 503);
  }
});

app.notFound((c) => c.json({ error: 'not_found' }, 404));

serve({ fetch: app.fetch, port }, (info) => {
  console.log(`HALAWIN API listening on port ${info.port}`);
});
