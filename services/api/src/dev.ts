import { serve } from '@hono/node-server';
import app from './index.js';

const port = Number(process.env.PORT ?? 8787);

serve({ fetch: app.fetch, port }, (info) => {
  console.log(`HALAWIN API listening on port ${info.port}`);
});
