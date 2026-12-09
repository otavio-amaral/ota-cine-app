# Web screenshots of the same screens

These are the web app (`referencia-web/`) captures that pair with the simulator captures
from `screenshots.yml` (see `CONTRACT.md`). Both sides use the same mock data: `tools/mockjf/server.py` and the ids in `ids.json`.

## 1. Serving the web app against the mock

The web app calls relative paths: `/jf/...` (Jellyfin), `GET /api/config` (returns `{lanBase}`) and
`POST /api/log`. So the web page has to be served from the **same origin** as the mock:

- If the mock serves the snapshot itself (static files from `referencia-web/` at `/`, plus `/api/config` →
  `{"lanBase": "http://127.0.0.1:8099/jf"}` and `/api/log` → 204), open `http://127.0.0.1:8099/`.
  Check `python tools/mockjf/server.py --help`.
- Otherwise, any static server with `/jf` proxied to the mock works. Without `/api/config` the app falls back to
  `location.origin + '/jf'`, which is fine.

Use `127.0.0.1` rather than `localhost` so the origin matches the native app's server.

## 2. Browser settings (match the simulator)

| Setting | Value |
|---|---|
| Viewport (portrait) | **the simulator's point size from `index.json` → `device.points`** (iPhone 16 Pro: 402x874; iPhone 15 Pro: 393x852). Use **390x844** only when comparing against the geometry in the specs. |
| Viewport (landscape) | the same, width and height swapped (for example 874x402 or 844x390) |
| deviceScaleFactor | 3 |
| isMobile / hasTouch | true / true. With touch, `touchUI()` is true, so the search field is **not** auto-focused, as on the native side. |
| User agent | an iPhone Safari UA. Chromium is fine for rendering, but it shows the SVG "liquid glass" refraction that Safari lacks. Use WebKit in Playwright to see what an iPhone really shows. |
| `prefers-reduced-motion` | **reduce**. This stops the hero autoplay (app.js `reduced()`), matching the native "no autoplay, slide 0". |
| `prefers-color-scheme` | dark |
| Wait before the screenshot | until the network is idle, plus about 1.5 s for the `img[data-fade]` fade-ins |

## 3. Login (once per browser context)

The session lives in `localStorage['cine.auth']`. Either log in through the form (`#lu` = `demo`,
`#lp` = `demo`, submit `#loginForm`), or set it before the page loads:

```js
// token and userId come from POST /jf/Users/AuthenticateByName {"Username":"demo","Pw":"demo"}
// (the mock always returns token m0ckt0ken0a7ac1e00000000000000001 and userId 0a7ac1e0000040008000000000000001)
localStorage.setItem('cine.auth', JSON.stringify({ token, userId, userName: 'demo', isAdmin: true }));
```

For the login screenshot, use a fresh context, or clear `cine.auth`.

## 4. Screen-by-screen equivalents

`{azkaban}` and the other keys are ids from `ids.json`. `{resume}` is the id that `index.json → device.ids.resume`
reports for the native run: with the current fixtures that is La La Land, `3def5acd37ad02ff3041cd750b828e06`.

| Native screenshot | Web URL | Extra steps on the web |
|---|---|---|
| `01-login` | `/#/entrar` (no `cine.auth`) | none. Do not focus `#lu`: blur it if focused (`document.activeElement.blur()`). |
| `02-home` | `/#/` | none |
| `03-home-scrolled` | `/#/` | `window.scrollTo(0, 900)`, then wait about 300 ms (top bar turns solid past 40 px) |
| `04-detail-azkaban` | `/#/filme/{azkaban}` | none |
| `05-detail-resume` | `/#/filme/{resume}` | none |
| `06-search` | `/#/buscar` | none (empty query shows "Navegar por gênero") |
| `07-search-harry` | `/#/buscar` | `q=document.querySelector('#q'); q.value='harry'; q.dispatchEvent(new Event('input')); q.blur()`. The web filters on the client; it does not call the search API. |
| `08-lista` | `/#/lista` | none |
| `09-grid-todos` | `/#/todos` | none |
| `10-colecao-harry-potter` | `/#/colecao/harry%20potter` | none |
| `11-player` | `/#/filme/{azkaban}` | click **"Do começo"** (`[data-play="{azkaban}"][data-start="0"]`), **not** "Continuar" (see below), wait for `#player.is-open` (at most 3.5 s), then run the **player pin** snippet below with `t = 1830` |
| `12-player-tracks` | as 11 | after the pin, click `#pTracksBtn` (opens `#pTracks`) |
| `13-player-landscape` | as 11 | landscape viewport |
| `14-player-tracks-landscape` | as 12 | landscape viewport |

Player pin (paused at `t`, controls visible: auto-hide only runs while playing).

The mock plays the same **60 s clip** for every film, while `RunTimeTicks` says about 2 h. So never seek the video past
the clip: "Continuar" (Azkaban resumes at 48:30) or `v.currentTime = 1830` jumps to the end, `ended` fires and app.js
closes the player. Start from the beginning, pause, and write the labels from the item's runtime, as the native demo mode
does (CONTRACT.md §3.6):

```js
const t = 1830, rt = 8520;               // Azkaban: RunTimeTicks / 1e7 (2 h 22 min)
const v = document.querySelector('#video');
v.pause();
await new Promise((r) => setTimeout(r, 400));   // let the pause's own timeupdate run first
const clock = (s) => { s = Math.floor(s); const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), x = s % 60;
  return (h ? h + ':' + String(m).padStart(2, '0') : m) + ':' + String(x).padStart(2, '0'); };
document.querySelector('#pCur').textContent = clock(t);            // 30:30
document.querySelector('#pLeft').textContent = '-' + clock(rt - t); // -1:51:30
const seek = document.querySelector('#pSeek');                      // max = 1000
seek.value = t / rt * 1000; seek.style.setProperty('--p', (seek.value / seek.max * 100) + '%');
document.querySelector('#player').classList.remove('is-idle', 'is-loading');
```

**Take the player screenshots last, then reset the mock.** Opening the player and pausing it send
`/Sessions/Playing` and `/Sessions/Playing/Progress`, and the mock stores that position (here about 0 s, which clears
Azkaban's resume point). The native workflow has the same order. After the web player shots, run
`curl -X POST http://127.0.0.1:8099/mock/reset` (or restart the mock) before taking any other screen again.

## 5. Optional: Playwright (Python) sketch

```python
# pip install playwright && python -m playwright install webkit
import json
from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:8099"
ids = json.load(open("tools/screenshots/ids.json", encoding="utf-8"))
W, H = 402, 874  # take these from the native index.json (device.points)

with sync_playwright() as p:
    b = p.webkit.launch()
    ctx = b.new_context(viewport={"width": W, "height": H}, device_scale_factor=3,
                        is_mobile=True, has_touch=True, reduced_motion="reduce", color_scheme="dark")
    page = ctx.new_page()
    page.goto(BASE + "/#/entrar"); page.wait_for_load_state("networkidle")
    page.screenshot(path="web-shots/01-login.png")
    page.fill("#lu", "demo"); page.fill("#lp", "demo"); page.click("#loginForm button[type=submit]")
    page.wait_for_load_state("networkidle")
    for name, hash_ in [("02-home", "#/"), ("04-detail-azkaban", f"#/filme/{ids['azkaban']}"),
                        ("06-search", "#/buscar"), ("08-lista", "#/lista"), ("09-grid-todos", "#/todos"),
                        ("10-colecao-harry-potter", "#/colecao/harry%20potter")]:
        page.goto(BASE + "/" + hash_); page.wait_for_load_state("networkidle"); page.wait_for_timeout(1500)
        page.screenshot(path=f"web-shots/{name}.png")
    b.close()
```

Save the web PNGs with the **same names** as the native ones (in a `web-shots/` folder), so each pair can be put side by side
(for example with Pillow, scaling both to the same height).
