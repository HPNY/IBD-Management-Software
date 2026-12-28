
const { chromium } = require('playwright');
const fs = require('fs');
const EXE = process.env.USERPROFILE + '\\AppData\\Local\\ms-playwright\\chromium-1228\\chrome-win64\\chrome.exe';
(async () => {
  const browser = await chromium.launch({ executablePath: EXE, headless: true, args: ['--disable-blink-features=AutomationControlled'] });
  const ctx = await browser.newContext({ locale: 'en-US', viewport: { width: 1440, height: 1000 } });
  await ctx.addInitScript(() => { Object.defineProperty(navigator, 'webdriver', { get: () => undefined }); });
  const page = await ctx.newPage();
  const calls = [];
  page.on('request', r => { if (/execute-api/.test(r.url())) calls.push({ m: r.method(), u: r.url(), q: r.postData() }); });
  page.on('response', async r => {
    if (/execute-api/.test(r.url())) {
      try { const t = await r.text(); const c = [...calls].reverse().find(x => x.u === r.url() && x.s === undefined); if (c) { c.s = r.status(); c.body = t.slice(0, 8000); } } catch(e) {}
    }
  });
  await page.goto('https://www.crohnscolitisfoundation.org/gutfriendlyrecipes-list/recipe/791614845/smoked-mackerel-p-t', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForTimeout(20000);
  for (const c of calls) console.log(c.m, c.s, c.u, 'len', (c.body || '').length);
  fs.writeFileSync('raw/detail_calls.json', JSON.stringify(calls, null, 1));
  console.log('--- keys of detail response ---');
  for (const c of calls) {
    if (c.body && /food\/\d+/.test(c.u)) { try { const d = JSON.parse(c.body); console.log(c.u, Object.keys(d)); const k = Object.keys(d)[0]; console.log('sub keys:', Object.keys(d[k] || {})); } catch(e) {} }
  }
  const txt = await page.innerText('body');
  console.log('PAGE TEXT SAMPLE:', txt.replace(/\n+/g, ' | ').slice(0, 900));
  await browser.close();
})().catch(e => { console.error('ERR', e.message); process.exit(1); });
