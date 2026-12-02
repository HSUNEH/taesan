// taesan-visual 캡처: 레퍼런스와 결과를 같은 조건으로 찍는다.
//   node capture.mjs <url|파일경로> --out <폴더> [--prefix ref_a] [--sizes 1440x900,390x844]
//        [--full] [--scroll 0,0.25,0.5,0.75,1] [--click "<selector>" --burst 1200:60] [--region "<selector>"] [--wait 800]
// --region: 그 요소 둘레만 잘라 찍는다(컴포넌트 모션 채점용). 영역은 화면 크기마다 처음 한 번만 재서 모든 프레임을 같은 틀로 찍는다.
//           숨어 있는 하위 요소의 자리까지 포함해 재지만, 높이 0에서 커지는 메뉴처럼 자리가 없는 것은 --pad(기본 48px)를 넉넉히 준다.
// 파일 이름: <prefix>_<d|m|WxH>_full.png, _scroll_050.png, _burst_0300.png  (d=1440x900, m=390x844)
// 페이지가 window.__visual.seek(p)를 노출하면 스크롤 지점은 그 함수로 이동한다(관성 스크롤 대응).
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { createRequire } from 'node:module';
import { pathToFileURL } from 'node:url';

const home = process.env.TAESAN_VISUAL_HOME || path.join(os.homedir(), '.cache', 'taesan-visual');
let chromium;
for (const base of [process.cwd(), home]) {
  try { ({ chromium } = createRequire(path.join(base, 'noop.js'))('playwright')); break; } catch {}
}
if (!chromium) { console.error(`✗ Playwright를 찾지 못했습니다. 먼저 실행: sh ${path.join(path.dirname(new URL(import.meta.url).pathname), 'setup.sh')}`); process.exit(1); }

const args = process.argv.slice(2);
const take = (k, d = null) => { const i = args.indexOf(k); if (i < 0) return d; const v = args[i + 1]; args.splice(i, 2); return v; };
const flag = k => { const i = args.indexOf(k); if (i < 0) return false; args.splice(i, 1); return true; };
const out = take('--out'); const prefix = take('--prefix', 'shot');
const sizes = take('--sizes', '1440x900,390x844').split(',').map(s => s.split('x').map(Number));
const scroll = take('--scroll'); const click = take('--click'); const burst = take('--burst');
const region = take('--region'); const pad = Number(take('--pad', '48')); const wait = Number(take('--wait', '800')); const full = flag('--full');
const target = args[0];
if (!target || !out) { console.error('usage: node capture.mjs <url|file> --out <dir> [--prefix p] [--sizes WxH,...] [--full] [--scroll 0,0.5,1] [--click sel --burst ms:step] [--wait ms]'); process.exit(2); }
const url = /^https?:|^file:/.test(target) ? target : pathToFileURL(path.resolve(target)).href;
fs.mkdirSync(out, { recursive: true });
const tag = ([w, h]) => (w === 1440 && h === 900 ? 'd' : w === 390 && h === 844 ? 'm' : `${w}x${h}`);
const name = (size, rest) => path.join(out, `${prefix}_${tag(size)}_${rest}.png`);

const browser = await chromium.launch();
const problems = [];
try {
  for (const size of sizes) {
    const [width, height] = size;
    const ctx = await browser.newContext({ viewport: { width, height }, deviceScaleFactor: 1, isMobile: width < 600, hasTouch: width < 600 });
    const page = await ctx.newPage();
    page.on('pageerror', e => problems.push(`${tag(size)} page error: ${e.message}`));
    await page.goto(url, { waitUntil: 'networkidle', timeout: 60000 }).catch(e => problems.push(`${tag(size)} load: ${e.message.split('\n')[0]}`));
    await page.evaluate(() => document.fonts && document.fonts.ready).catch(() => {});
    await page.waitForTimeout(wait);
    // 깨짐 신호: 가로 스크롤
    const overflow = await page.evaluate(() => document.documentElement.scrollWidth - innerWidth).catch(() => 0);
    if (overflow > 1) problems.push(`${tag(size)} 가로 스크롤 ${overflow}px`);

    let clip;
    if (region) {
      // 요소와 모든 하위 요소(투명하게 숨어 있는 메뉴 포함)의 영역을 합친다
      const b = await page.evaluate(sel => {
        const el = document.querySelector(sel); if (!el) return null;
        let x1 = Infinity, y1 = Infinity, x2 = -Infinity, y2 = -Infinity;
        for (const n of [el, ...el.querySelectorAll('*')]) {
          const r = n.getBoundingClientRect(); if (!r.width && !r.height) continue;
          x1 = Math.min(x1, r.left); y1 = Math.min(y1, r.top); x2 = Math.max(x2, r.right); y2 = Math.max(y2, r.bottom);
        }
        return x1 === Infinity ? null : { x: x1, y: y1, width: x2 - x1, height: y2 - y1 };
      }, region).catch(() => null);
      if (b) { const x = Math.max(0, b.x - pad), y = Math.max(0, b.y - pad); clip = { x, y, width: Math.min(width - x, b.width + pad * 2), height: Math.min(height - y, b.height + pad * 2) }; }
      else problems.push(`${tag(size)} region ${region}: 요소를 찾지 못해 화면 전체를 찍음`);
    }
    const shot = async f => { await page.screenshot({ path: f, clip }); console.log(f); };
    if (full) { await page.screenshot({ path: name(size, 'full'), fullPage: true }); console.log(name(size, 'full')); }
    if (scroll) {
      for (const p of scroll.split(',').map(Number)) {
        await page.evaluate(async p => {
          if (window.__visual && typeof window.__visual.seek === 'function') { await window.__visual.seek(p); }
          else { const max = document.documentElement.scrollHeight - innerHeight; window.scrollTo({ top: max * p, behavior: 'instant' }); }
          await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
        }, p);
        await page.waitForTimeout(250);
        const f = name(size, `scroll_${String(Math.round(p * 100)).padStart(3, '0')}`);
        await shot(f);
      }
    }
    if (click && burst) {
      const [len, step] = burst.split(':').map(Number);
      await page.evaluate(() => window.scrollTo(0, 0));
      const el = page.locator(click).first();
      await el.scrollIntoViewIfNeeded().catch(() => {});
      await el.click({ timeout: 10000 }).catch(e => problems.push(`${tag(size)} click ${click}: ${e.message.split('\n')[0]}`));
      const t0 = Date.now();
      for (let t = 0; t <= len; t += step) {
        const lag = t - (Date.now() - t0); if (lag > 0) await page.waitForTimeout(lag);
        const late = Date.now() - t0 - t;
        if (late > step / 2) problems.push(`${tag(size)} burst ${t}ms 프레임이 ${late}ms 늦게 찍힘. --burst 간격을 늘리거나 --region으로 영역을 줄인다`);
        await shot(name(size, `burst_${String(t).padStart(4, '0')}`));
      }
    }
    if (!full && !scroll && !(click && burst)) await shot(name(size, 'view'));
    await ctx.close();
  }
} finally { await browser.close(); }
if (problems.length) { console.log('! 확인할 것:'); for (const p of problems) console.log('  - ' + p); }
