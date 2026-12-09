// Prints do site (staging contra o mock) com o Chrome instalado, sem dependências.
// Uso:
//   node tools/shoot-web.mjs --out <pasta> [--base http://127.0.0.1:8098] [--size 390x844] [--scale 3]
//        [--mobile] [--routes "#/,#/filme/<id>,#/buscar"] [--wait 1800] [--js "<código antes do print>"]
//        [--full] [--dark] [--reduced]
// Entra com o token FIXO de teste do mock (tools/mockjf/README.md), que só vale no mock.
import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync, existsSync, mkdtempSync } from 'node:fs';
import { join } from 'node:path';
import { tmpdir } from 'node:os';

const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const flag = (k) => process.argv.includes('--' + k);
const base = arg('base', 'http://127.0.0.1:8098');
if (!/^http:\/\/(127\.0\.0\.1|localhost|\[::1\]):\d+/.test(base)) { console.error('base precisa ser local (mock)'); process.exit(2); }
const out = arg('out', 'shots'); mkdirSync(out, { recursive: true });
const [w, h] = arg('size', '390x844').split('x').map(Number);
const scale = Number(arg('scale', flag('mobile') ? 3 : 1));
const routes = arg('routes', '#/').split(',').map((s) => s.trim()).filter(Boolean);
const wait = Number(arg('wait', 1800));
const preJs = arg('js', '');
const AUTH = JSON.stringify({ token: 'm0ckt0ken0a7ac1e00000000000000001', userId: '0a7ac1e0000040008000000000000001', userName: 'demo', isAdmin: true });

const chromes = ['C:/Program Files/Google/Chrome/Application/chrome.exe', 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe'];
const exe = chromes.find(existsSync);
const port = 9300 + Math.floor(Math.random() * 500);
const prof = mkdtempSync(join(tmpdir(), 'shoot-'));
const ch = spawn(exe, ['--headless=new', `--remote-debugging-port=${port}`, `--user-data-dir=${prof}`, '--no-first-run', '--hide-scrollbars', '--mute-audio', 'about:blank'], { stdio: 'ignore' });
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let ws, id = 0; const pend = new Map();
const send = (method, params = {}) => new Promise((res, rej) => { const i = ++id; pend.set(i, { res, rej }); ws.send(JSON.stringify({ id: i, method, params })); });
try {
  let target;
  for (let i = 0; i < 50 && !target; i++) { try { const l = await (await fetch(`http://127.0.0.1:${port}/json`)).json(); target = l.find((t) => t.type === 'page'); } catch { await sleep(200); } }
  ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((r) => ws.addEventListener('open', r, { once: true }));
  ws.addEventListener('message', (e) => { const m = JSON.parse(e.data); if (m.id && pend.has(m.id)) { const p = pend.get(m.id); pend.delete(m.id); m.error ? p.rej(new Error(m.error.message)) : p.res(m.result); } });
  await send('Page.enable'); await send('Runtime.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: w, height: h, deviceScaleFactor: scale, mobile: flag('mobile') });
  if (flag('mobile')) {
    await send('Emulation.setTouchEmulationEnabled', { enabled: true, maxTouchPoints: 5 });
    await send('Emulation.setUserAgentOverride', { userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1' });
  }
  const feats = [{ name: 'prefers-color-scheme', value: 'dark' }];
  if (flag('reduced')) feats.push({ name: 'prefers-reduced-motion', value: 'reduce' });
  await send('Emulation.setEmulatedMedia', { features: feats });
  await send('Page.navigate', { url: base + '/' }); await sleep(800);
  if (!flag('noauth')) await send('Runtime.evaluate', { expression: `localStorage.setItem('cine.auth', ${JSON.stringify(AUTH)})` });
  for (const r of routes) {
    await send('Page.navigate', { url: base + '/' + r.replace(/^\//, '') }); await sleep(400);
    await send('Runtime.evaluate', { expression: 'location.reload()' }); await sleep(wait);
    if (preJs) { await send('Runtime.evaluate', { expression: `(async()=>{${preJs}})()`, awaitPromise: true }); await sleep(700); }
    const errs = await send('Runtime.evaluate', { expression: 'JSON.stringify(window.__errs||[])', returnByValue: true });
    const params = { format: 'png', captureBeyondViewport: flag('full') };
    if (flag('full')) { const m = await send('Page.getLayoutMetrics'); params.clip = { x: 0, y: 0, width: w, height: Math.min(m.cssContentSize.height, 6000), scale: 1 }; }
    const shot = await send('Page.captureScreenshot', params);
    const name = (r.replace(/[^a-z0-9]+/gi, '_').replace(/^_|_$/g, '') || 'home') + `_${w}x${h}.png`;
    writeFileSync(join(out, name), Buffer.from(shot.data, 'base64'));
    console.log('ok', join(out, name), errs.result && errs.result.value !== '[]' ? 'errs=' + errs.result.value : '');
  }
} catch (e) { console.error('falhou:', e.message); process.exitCode = 1; }
finally { try { ws && ws.close(); } catch {} ch.kill(); }
