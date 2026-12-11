// 執行還原：node shots/ui-02-restore.js tables|full
//   tables：指定表 shop.orders；full：全庫。兩者都從「風險操作」清單點 UPDATE shop.orders 那一筆的「還原到這之前」
const { open, login, shot, BASE } = require('./ui-lib');
const mode = process.argv[2] || 'tables';
const P = mode === 'tables' ? '1' : '2';           // 截圖編號：1x 指定表、2x 全庫
(async () => {
  const { browser, page } = await open();
  await login(page);
  await page.goto(BASE + (mode === 'tables' ? '/restore/tables/' : '/restore/'));
  await page.evaluate(() => { const s = document.getElementById('sub'); const o = [...s.options].find((o) => o.text.includes('shop_mysql84')); s.value = o.value; s.dispatchEvent(new Event('change')); });
  await page.waitForFunction(() => document.getElementById('backup').options.length && document.getElementById('backup').value, null, { timeout: 60000 });
  const t0 = Date.now();
  await page.click('#load-window');
  await page.waitForSelector('#step-time:not([hidden])', { timeout: 900000 });
  console.log('讀取可還原時段：', ((Date.now() - t0) / 1000).toFixed(1), '秒');
  await page.waitForTimeout(1500);
  if (mode === 'tables') {
    await page.check('[data-table="shop.orders"]');
    await page.waitForTimeout(300);
    await shot(page, `${P}1-table-picker.png`, { fullPage: true, clip: await box(page, '#step-backup', '#step-tables') });
  } else {
    await shot(page, `${P}1-backup.png`, { fullPage: true, clip: await box(page, '#step-backup', '#step-backup') });
  }
  // 風險操作清單：UPDATE shop.orders 那一筆 → 還原到這之前
  const row = page.locator('#notable-list tr', { hasText: 'shop.orders' }).filter({ hasText: /UPDATE/ }).first();
  await row.locator('[data-notable]').click();
  await page.waitForTimeout(800);
  await shot(page, `${P}2-timeline.png`, { fullPage: true, clip: await box(page, '#step-time', '#step-time') });
  await page.evaluate(() => { const s = document.getElementById('restore_host'); s.value = s.options[0].value; s.dispatchEvent(new Event('change')); });
  if (mode === 'full') await page.check('#wipe_datadir');
  await page.fill('#mysql_password', 'ChangeMe_Root_2026');
  await page.fill('#reason', mode === 'tables' ? 'UPDATE shop.orders 忘了加 WHERE，只還原 orders 到事故前一筆' : '全庫還原到 UPDATE shop.orders 事故前一筆（比較用）');
  await page.waitForTimeout(800);
  await shot(page, `${P}3-target.png`, { fullPage: true, clip: await box(page, '#step-target', '#submit-restore') });
  if (process.env.NOSUBMIT) { await browser.close(); return; }   // 只重拍精靈畫面
  await Promise.all([page.waitForURL(/records\/\d+/, { timeout: 60000 }), page.click('#submit-restore')]);
  const url = page.url();
  console.log('工單：', url);
  await page.waitForTimeout(12000);
  await shot(page, `${P}4-running.png`, { fullPage: true });
  for (let i = 0; i < 600; i++) {
    const st = await page.evaluate(async (u) => (await (await fetch(u + 'status/')).json()), url);
    if (['succeeded', 'failed', 'cancelled'].includes(st.status || (st.job && st.job.status))) { console.log('狀態：', st.status || st.job.status); break; }
    await page.waitForTimeout(2000);
  }
  await page.goto(url);
  await page.waitForTimeout(2000);
  await shot(page, `${P}5-done.png`, { fullPage: true });
  console.log('URL', url);
  await browser.close();
})();
// 兩個元素合起來的截圖範圍（左右用 main 的寬度）
async function box(page, a, b) {
  // 截長區塊時把固定在上方的頁首改成一般排版，避免疊在截圖中間
  await page.evaluate(() => document.querySelectorAll('body *').forEach((el) => { const p = getComputedStyle(el).position; if ((p === 'sticky' || p === 'fixed') && !el.closest('#table-picker')) el.style.position = 'static'; }));
  await page.locator(a).scrollIntoViewIfNeeded();
  const r1 = await page.locator(a).boundingBox(); const r2 = await page.locator(b).boundingBox();
  const m = await page.locator('main').boundingBox();
  const sy = await page.evaluate(() => window.scrollY);
  return { x: m.x, y: r1.y + sy - 16, width: m.width, height: r2.y + r2.height - r1.y + 32 };
}
