
const { chromium } = require('playwright');
const path = require('path');
const EXE = process.env.USERPROFILE + '\\AppData\\Local\\ms-playwright\\chromium-1228\\chrome-win64\\chrome.exe';
(async () => {
  const browser = await chromium.launch({ executablePath: EXE, headless: true });
  const page = await browser.newPage({ viewport: { width: 1400, height: 950 } });
  const errs = [];
  page.on('pageerror', e => errs.push(e.message));
  page.on('console', m => { if (m.type() === 'error') errs.push('console: ' + m.text()); });
  await page.goto('file:///' + path.resolve('output/食谱筛选器.html').replace(/\\/g, '/'), { waitUntil: 'load' });
  await page.waitForTimeout(2500);
  const total = await page.textContent('#cnt');
  const cards = await page.$$eval('.card', els => els.length);
  const chips = await page.$$eval('.chip', els => els.length);
  console.log('initial count:', total, '| cards:', cards, '| chips:', chips);
  // 点第一个标签做 AND 筛选
  await page.click('.chip');
  await page.waitForTimeout(900);
  console.log('after 1 chip:', await page.textContent('#cnt'), '| sel:', await page.textContent('#sel'));
  // 再加第二个标签（AND）
  const chipsAll = await page.$$('.chip');
  await chipsAll[21].click();
  await page.waitForTimeout(900);
  console.log('after 2 chips (AND):', await page.textContent('#cnt'));
  // 切 OR
  await page.selectOption('#mode', 'or');
  await page.waitForTimeout(900);
  console.log('after mode=OR:', await page.textContent('#cnt'));
  // 搜索
  await page.fill('#q', 'chicken');
  await page.waitForTimeout(900);
  console.log('search chicken:', await page.textContent('#cnt'));
  await page.screenshot({ path: 'raw/explorer1.png' });
  // 打开详情
  await page.click('.chip.on');
  await page.selectOption('#mode', 'and');
  await page.fill('#q', '');
  await page.waitForTimeout(800);
  await page.click('.card');
  await page.waitForTimeout(700);
  const dlgTitle = await page.textContent('#dlg h2');
  const dlgLis = await page.$$eval('#dlg li', els => els.length);
  console.log('modal:', dlgTitle, '| li count:', dlgLis);
  await page.screenshot({ path: 'raw/explorer2.png' });
  console.log('JS errors:', errs.length ? errs : 'none');
  await browser.close();
})().catch(e => { console.error('ERR', e.message); process.exit(1); });
