# JEMSU Studio

A single-file web app for making videos with the JEMSU API: create, watch renders, browse your library.

- `index.html`: the whole app. No build step. It makes videos only: no image-model picker, and every request sends `music: false`.
- `worker.js`: a Cloudflare Worker that serves the app and the API from one address. Start here.
- `proxy-worker.js`: an API-only CORS proxy, if you host the page elsewhere.

## Using it (works on a phone)

The JEMSU API blocks calls from web pages on other sites (no CORS headers), and Claude's artifact viewer blocks all outside calls. `worker.js` gets around both: one free Cloudflare Worker serves the app *and* forwards `/api/v1/*` to JEMSU from the same address, so there is nothing for the browser to block.

1. Sign up at dash.cloudflare.com (free).
2. Workers & Pages > Create > Create Worker, name it `jemsu-studio`, Deploy.
3. Edit code, replace everything with `worker.js`, Deploy.
4. Open `https://jemsu-studio.<your-subdomain>.workers.dev`, go to Settings and add your API key.

The worker loads `index.html` from this branch on GitHub, so pushing changes here updates the app (within a few minutes). With no key saved the app runs in sample mode.

Keys live only in your browser's localStorage. You can save several, name them and switch between them. Each key tracks its own jobs.

`proxy-worker.js` is the older API-only proxy, for when you host the page somewhere else.

## Video length

Each model has a maximum length, and none goes above 30 seconds. The limits are in `MAXLEN` near the top of the script in `index.html`:

| Model | Max |
| --- | --- |
| magi-2 | 30s |
| seedance (default) | 30s |
| omni | 20s |
| grok | 15s |
| wan | 15s |

Change these if JEMSU's real limits differ.

## Notes

- `POST /videos` is sent once and never retried automatically.
- Rendering jobs are checked every 10 seconds and saved in localStorage, so they pick up again after a reload.
- Signed video links expire after an hour. Opening a video re-fetches the job when its link is older than 50 minutes, and the player retries once if the link has already expired.
