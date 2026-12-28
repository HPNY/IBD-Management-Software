
const { chromium } = require('playwright');
const fs = require('fs');
const EXE = process.env.USERPROFILE + '\\AppData\\Local\\ms-playwright\\chromium-1228\\chrome-win64\\chrome.exe';
(async () => {
  const browser = await chromium.launch({ executablePath: EXE, headless: true, args: ['--disable-blink-features=AutomationControlled'] });
  const ctx = await browser.newContext({ locale: 'en-US', viewport: { width: 1440, height: 1000 } });
  await ctx.addInitScript(() => { Object.defineProperty(navigator, 'webdriver', { get: () => undefined }); });
  const page = await ctx.newPage();
  await page.goto('https://www.crohnscolitisfoundation.org/gutfriendlyrecipes-list', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForTimeout(20000);
  const seen = new Map();
  for (let i = 0; i < 120; i++) {
    const hrefs = await page.evaluate(() => [...document.querySelectorAll('a[href*="/recipe/"]')].map(a => a.getAttribute('href')));
    for (const h of hrefs) {
      const m = h.match(/\/recipe\/(\d+)\/(.+)$/);
      if (m) seen.set(m[1], { id: m[1], slug: m[2], href: h });
    }
    const before = await page.evaluate(() => document.body.scrollHeight);
    await page.mouse.wheel(0, 12000);
    await page.waitForTimeout(700);
    const after = await page.evaluate(() => document.body.scrollHeight);
    if (i % 10 === 9) console.log('iter', i, 'recipes', seen.size, 'scrollH', after);
    if (seen.size >= 535) break;
    if (after === before && i > 15) { console.log('no more scroll growth at iter', i, 'recipes', seen.size); break; }
  }
  console.log('TOTAL recipes collected:', seen.size);
  fs.writeFileSync('raw/recipe_links.json', JSON.stringify([...seen.values()], null, 1));
  await browser.close();
})().catch(e => { console.error('ERR', e.message); process.exit(1); });
