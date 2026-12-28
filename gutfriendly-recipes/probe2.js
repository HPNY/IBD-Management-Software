
const { chromium } = require('playwright');
const EXE = process.env.USERPROFILE + '\\AppData\\Local\\ms-playwright\\chromium-1228\\chrome-win64\\chrome.exe';
(async () => {
  const browser = await chromium.launch({ executablePath: EXE, headless: true, args: ['--disable-blink-features=AutomationControlled'] });
  const ctx = await browser.newContext({ locale: 'en-US', viewport: { width: 1440, height: 1000 } });
  await ctx.addInitScript(() => { Object.defineProperty(navigator, 'webdriver', { get: () => undefined }); });
  const page = await ctx.newPage();
  // bogus slug test
  const r = await page.goto('https://www.crohnscolitisfoundation.org/gutfriendlyrecipes-list/recipe/791614845/bogus-slug-xyz', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForTimeout(18000);
  const t = await page.innerText('body');
  console.log('BOGUS SLUG status', r.status(), 'has title?', t.includes('Smoked Mackerel'), '| title:', await page.title());
  // look for load-more button on list page
  await page.goto('https://www.crohnscolitisfoundation.org/gutfriendlyrecipes-list', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForTimeout(18000);
  const btns = await page.evaluate(() => [...document.querySelectorAll('button, a[class*=load], [class*=more]')].map(b => (b.innerText || '').trim()).filter(Boolean).slice(0, 30));
  const total = await page.evaluate(() => { const m = document.body.innerText.match(/(\d+)\s*recipes?/i); return m ? m[0] : null; });
  console.log('total label:', total);
  console.log('buttons:', JSON.stringify(btns));
  await browser.close();
})().catch(e => { console.error('ERR', e.message); process.exit(1); });
