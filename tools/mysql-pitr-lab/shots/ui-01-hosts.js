// 登入、總覽、主機連線（測試連線）
const { open, login, shot, BASE } = require('./ui-lib');
(async () => {
  const { browser, page } = await open();
  await login(page, true);
  await shot(page, '03-dashboard.png');
  await page.goto(BASE + '/hosts/');
  await page.$$eval('[data-test-url]', (bs) => bs.forEach((b) => b.click()));
  await page.waitForFunction(() => ![...document.querySelectorAll('[data-test-url]')].some((b) => b.disabled), null, { timeout: 120000 });
  await page.click('text=全部展開');
  await page.waitForTimeout(1000);
  await shot(page, '04-hosts.png');
  await browser.close();
})();
