# JEMSU Studio

A single-file web app for making videos with the JEMSU API: create, watch renders, browse your library.

- `index.html`: the whole app. No build step. It makes videos only: no image-model picker, and every request sends `music: false`.
- `proxy-worker.js`: a small Cloudflare Worker that adds CORS headers in front of the JEMSU API.

## Using it

1. Open `index.html` in a browser. With no key saved it runs in sample mode, with fake data and nothing sent anywhere.
2. Go to **Settings** and add one or more JEMSU API keys. You can name them, switch the active key from the sidebar, and remove them. Keys live only in this browser's localStorage. Each key tracks its own jobs.
3. The JEMSU API doesn't send CORS headers right now, so browsers block direct calls from other sites. Deploy `proxy-worker.js` as a Cloudflare Worker, then set **Settings → API address** to `https://<your-worker>.workers.dev/api/v1`.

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
