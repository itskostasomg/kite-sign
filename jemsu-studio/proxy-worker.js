// JEMSU CORS proxy, for Cloudflare Workers (free plan is plenty).
// The JEMSU API does not send CORS headers, so browsers refuse to let a web page
// call it directly. This worker forwards /api/v1/* to JEMSU and adds the headers.
// Your API key is never stored here: the page sends it on every request and the
// worker just passes the Authorization header along.
//
// Deploy: dash.cloudflare.com > Workers & Pages > Create > "Hello World" worker,
// paste this file, Deploy. Then in JEMSU Studio > Settings > API address, use
// https://<your-worker>.workers.dev/api/v1

const UPSTREAM = 'https://app-staging.jemsu.ai';

// Optional: lock the proxy to the pages you use, e.g. ['https://you.github.io'].
// Leave empty to allow any origin (including a file opened from disk).
const ALLOWED_ORIGINS = [];

export default {
  async fetch(request) {
    const origin = request.headers.get('Origin') || '*';
    if (ALLOWED_ORIGINS.length && !ALLOWED_ORIGINS.includes(origin)) {
      return new Response('Origin not allowed', { status: 403 });
    }
    const cors = {
      'Access-Control-Allow-Origin': origin,
      'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
      'Access-Control-Allow-Headers': 'Authorization, Content-Type',
      'Access-Control-Max-Age': '86400',
      'Vary': 'Origin'
    };
    if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });

    const url = new URL(request.url);
    if (!url.pathname.startsWith('/api/v1/')) {
      return new Response('Not found', { status: 404, headers: cors });
    }
    if (request.method !== 'GET' && request.method !== 'POST') {
      return new Response('Method not allowed', { status: 405, headers: cors });
    }

    const headers = new Headers();
    for (const h of ['Authorization', 'Content-Type']) {
      const v = request.headers.get(h);
      if (v) headers.set(h, v);
    }
    const upstream = await fetch(UPSTREAM + url.pathname + url.search, {
      method: request.method,
      headers,
      body: request.method === 'POST' ? await request.arrayBuffer() : undefined
    });
    const out = new Response(upstream.body, upstream);
    for (const [k, v] of Object.entries(cors)) out.headers.set(k, v);
    return out;
  }
};
