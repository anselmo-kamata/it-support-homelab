// Screenshots of the lab web UIs for the README, taken with headless Edge over the DevTools protocol.
// Usage: ADMINPASS=... node tools/shoot.mjs <outDir>
import { spawn } from 'node:child_process';
import { mkdirSync, writeFileSync, mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const OUT = process.argv[2] ?? 'screenshots';
const EDGE = 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe';
const PORT = 9333;
const BASE = 'http://localhost:8080/helpdesk/scp/';
mkdirSync(OUT, { recursive: true });

const edge = spawn(EDGE, ['--headless=new', `--remote-debugging-port=${PORT}`, '--window-size=1366,860',
  `--user-data-dir=${mkdtempSync(join(tmpdir(), 'shoot-'))}`, 'about:blank'], { stdio: 'ignore' });
const sleep = ms => new Promise(r => setTimeout(r, ms));
let target;
for (let i = 0; i < 40 && !target; i++) {
  await sleep(250);
  try { target = (await (await fetch(`http://127.0.0.1:${PORT}/json`)).json()).find(t => t.type === 'page'); } catch {}
}
const ws = new WebSocket(target.webSocketDebuggerUrl);
await new Promise(r => ws.addEventListener('open', r));
let seq = 0; const waiting = new Map();
ws.addEventListener('message', e => { const m = JSON.parse(e.data); if (waiting.has(m.id)) { waiting.get(m.id)(m.result); waiting.delete(m.id); } });
const cdp = (method, params = {}) => new Promise(r => { const id = ++seq; waiting.set(id, r); ws.send(JSON.stringify({ id, method, params })); });
const js = expr => cdp('Runtime.evaluate', { expression: expr, awaitPromise: true });
const go = async url => { await cdp('Page.navigate', { url }); await sleep(1800); };
const shot = async (name, clipSelector) => {
  let clip;
  if (clipSelector) {
    const r = await js(`(() => { window.scrollTo(0, 0);
      const st = document.createElement('style'); st.textContent = '.sticky.bar, .sticky { position: static !important; top: auto !important; }';
      document.head.appendChild(st);
      const b = document.querySelector(${JSON.stringify(clipSelector)}).getBoundingClientRect();
      return JSON.stringify({x: b.x + scrollX, y: b.y + scrollY, width: b.width, height: b.height}); })()`);
    clip = { ...JSON.parse(r.result.value), scale: 1 };
  }
  const { data } = await cdp('Page.captureScreenshot', { format: 'png', captureBeyondViewport: true, ...(clip && { clip }) });
  writeFileSync(join(OUT, name), Buffer.from(data, 'base64'));
  console.log('saved', name);
};

await cdp('Page.enable');
await cdp('Emulation.setDeviceMetricsOverride', { width: 1366, height: 860, deviceScaleFactor: 1.5, mobile: false });
await go(BASE + 'login.php');
await js(`document.querySelector('#name').value='akamata'; document.querySelector('#pass').value=${JSON.stringify(process.env.ADMINPASS)};
          document.querySelector('form#login, form').requestSubmit ? document.querySelector('button[type=submit]').click() : 0;`);
await sleep(2500);

await go(BASE + 'tickets.php?queue=8');
await shot('osticket-closed-queue.png', '#container');

const ids = JSON.parse((await js(`JSON.stringify([...document.querySelectorAll('a.preview')].map(a => a.getAttribute('href')))`)).result.value);
const first = ids.find(h => h) ;
// Open the oldest ticket (LNX-001) to show the full thread: user message, internal note, reply, closed
const all = JSON.parse((await js(`JSON.stringify([...document.querySelectorAll('tr')].map(tr => [tr.innerText, (tr.querySelector('a.preview')||{}).href]).filter(x => x[1]))`)).result.value);
const lnx1 = all.find(([text]) => text.includes('LNX-001'))?.[1] ?? first;
await go(lnx1);
await shot('osticket-ticket-thread.png', '#container');

ws.close(); edge.kill();
