
const { chromium } = require('playwright');
const EXE = process.env.USERPROFILE + '\\AppData\\Local\\ms-playwright\\chromium-1228\\chrome-win64\\chrome.exe';
(async () => {
  const browser = await chromium.launch({ executablePath: EXE, headless: true, args: ['--disable-blink-features=AutomationControlled'] });
  const ctx = await browser.newContext({ locale: 'en-US', viewport: { width: 1440, height: 900 } });
  await ctx.addInitScript(() => { Object.defineProperty(navigator, 'webdriver', { get: () => undefined }); });
  const page = await ctx.newPage();
  await page.goto('https://www.crohnscolitisfoundation.org/gutfriendlyrecipes-list', { waitUntil: 'domcontentloaded', timeout: 90000 });
  await page.waitForTimeout(20000);
  const info = await page.evaluate(() => {
    const links = [...document.querySelectorAll('a')].map(a => a.getAttribute('href')).filter(h => h && /recipe/i.test(h));
    const cards = document.querySelectorAll('#root [class*="card"], #root [class*="Card"]');
    const firstCardHtml = cards[0] ? cards[0].outerHTML.slice(0, 1500) : null;
    return { links: [...new Set(links)].slice(0, 20), cardCount: cards.length, firstCardHtml, bodyLen: document.body.innerText.length };
  });
  console.log(JSON.stringify(info, null, 1).slice(0, 4000));
  await browser.close();
})().catch(e => { console.error('ERR', e.message); process.exit(1); });
