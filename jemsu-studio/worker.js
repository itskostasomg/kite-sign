// JEMSU Studio on one Cloudflare Worker: serves the app page and forwards API calls
// from the same address, so the browser never hits a CORS block.
// Your API key is not stored here; the page sends it with each request.
const UPSTREAM = 'https://app-staging.jemsu.ai';
const PAGE = 'https://raw.githubusercontent.com/itskostasomg/kite-sign/claude/jemsu-studio-app-a6xlro/jemsu-studio/index.html';

export default {
  async fetch(request) {
    const url = new URL(request.url);

    if (url.pathname.startsWith('/api/v1/')) {
      if (request.method !== 'GET' && request.method !== 'POST') return new Response('Method not allowed', { status: 405 });
      const headers = new Headers();
      for (const h of ['Authorization', 'Content-Type', 'Accept']) {
        const v = request.headers.get(h);
        if (v) headers.set(h, v);
      }
      const r = await fetch(UPSTREAM + url.pathname + url.search, {
        method: request.method,
        headers,
        body: request.method === 'POST' ? await request.arrayBuffer() : undefined
      });
      const out = new Response(r.body, r);
      out.headers.set('Cache-Control', 'no-store');
      return out;
    }

    if (url.pathname === '/' || url.pathname === '/index.html') {
      const r = await fetch(PAGE, { cf: { cacheTtl: 60 } });
      if (!r.ok) return new Response(`Couldn't load the app from GitHub (${r.status}).`, { status: 502 });
      const html = (await r.text()).replace('<head>', '<head>\n<meta name="jemsu-proxy" content="1">');
      return new Response(html, { headers: { 'Content-Type': 'text/html; charset=utf-8', 'Cache-Control': 'no-cache' } });
    }

    return new Response('Not found', { status: 404 });
  }
};
