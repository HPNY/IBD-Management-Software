
const { chromium } = require('playwright');
const fs = require('fs');
const EXE = process.env.USERPROFILE + '\\AppData\\Local\\ms-playwright\\chromium-1228\\chrome-win64\\chrome.exe';

(async () => {
  const headed = process.argv.includes('--headed');
  const browser = await chromium.launch({
    executablePath: EXE,
    headless: !headed,
    args: ['--disable-blink-features=AutomationControlled', '--no-sandbox'],
  });
  const ctx = await browser.newContext({ locale: 'en-US', viewport: { width: 1440, height: 900 } });
  await ctx.addInitScript(() => { Object.defineProperty(navigator, 'webdriver', { get: () => undefined }); });
  const page = await ctx.newPage();
  const apiCalls = [];
  page.on('request', (req) => {
    const u = req.url();
    if (/amazonaws\.com|execute-api/i.test(u)) {
      apiCalls.push({ method: req.method(), url: u, postData: req.postData() || null, status: null, body: null });
    }
  });
  page.on('response', async (res) => {
    const u = res.url();
    if (/amazonaws\.com|execute-api/i.test(u)) {
      try {
        const rec = [...apiCalls].reverse().find((c) => c.url === u && c.status === null);
        const txt = await res.text();
        if (rec) { rec.status = res.status(); rec.body = txt.slice(0, 30000); }
      } catch (e) {}
    }
  });
  const resp = await page.goto('https://www.crohnscolitisfoundation.org/gutfriendlyrecipes-list', { waitUntil: 'domcontentloaded', timeout: 90000 });
  console.log('status', resp && resp.status());
  for (let i = 0; i < 45; i++) {
    await page.waitForTimeout(2000);
    if (apiCalls.length > 0) { console.log('api calls after', (i + 1) * 2, 's:', apiCalls.length); break; }
    if (i % 5 === 4) console.log('waiting', (i + 1) * 2, 's, title=', await page.title());
  }
  await page.waitForTimeout(10000);
  console.log('final title', await page.title());
  fs.writeFileSync('raw/net_capture.json', JSON.stringify(apiCalls, null, 2));
  console.log('API SUMMARY:', JSON.stringify(apiCalls.map((c) => [c.method, c.url, c.status, (c.body || '').length]), null, 1).slice(0, 4000));
  await page.screenshot({ path: 'raw/page.png' });
  console.log('TEXT:', (await page.innerText('body')).replace(/\n+/g, ' | ').slice(0, 1200));
  await browser.close();
})().catch((e) => { console.error('ERR', e && e.message); process.exit(1); });
