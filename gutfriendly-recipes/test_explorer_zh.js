
const { chromium } = require('playwright');
const path = require('path');
const EXE = process.env.USERPROFILE + '\\AppData\\Local\\ms-playwright\\chromium-1228\\chrome-win64\\chrome.exe';
(async () => {
  const browser = await chromium.launch({ executablePath: EXE, headless: true });
  const page = await browser.newPage({ viewport: { width: 1400, height: 950 } });
  const errs = [];
  page.on('pageerror', e => errs.push(e.message));
  await page.goto('file:///' + path.resolve('output/食谱筛选器_中文版.html').replace(/\\/g, '/'), { waitUntil: 'load' });
  await page.waitForTimeout(2500);
  console.log('初始:', await page.textContent('#cnt'), '| 卡片:', (await page.$$('.card')).length, '| 标签:', (await page.$$('.chip')).length);
  console.log('首个菜名:', await page.textContent('.card .name'));
  // 中文搜索
  await page.fill('#q', '鸡');
  await page.waitForTimeout(800);
  console.log('搜索"鸡":', await page.textContent('#cnt'));
  await page.fill('#q', 'chicken');
  await page.waitForTimeout(800);
  console.log('搜索"chicken"(英文名):', await page.textContent('#cnt'));
  await page.fill('#q', '');
  // 标签筛选
  const chips = await page.$$('.chip');
  await chips[3].click(); await page.waitForTimeout(600);
  console.log('1 标签:', await page.textContent('#cnt'));
  await chips[30].click(); await page.waitForTimeout(600);
  console.log('2 标签 AND:', await page.textContent('#cnt'));
  await page.selectOption('#mode', 'or'); await page.waitForTimeout(600);
  console.log('2 标签 OR:', await page.textContent('#cnt'));
  await page.selectOption('#maxmin', '30'); await page.waitForTimeout(600);
  console.log('OR + 30分钟内:', await page.textContent('#cnt'));
  // 打开详情
  await page.click('.card'); await page.waitForTimeout(700);
  console.log('详情标题:', await page.textContent('#dlg h2'));
  console.log('详情配料数:', (await page.$$('#dlg ul li')).length, '| 步骤数:', (await page.$$('#dlg ol li')).length);
  console.log('第一条配料:', (await page.textContent('#dlg ul li')).slice(0, 40));
  console.log('第一条步骤:', (await page.textContent('#dlg ol li')).slice(0, 40));
  console.log('JS 错误:', errs.length ? errs : '无');
  await browser.close();
})().catch(e => { console.error('ERR', e.message); process.exit(1); });
