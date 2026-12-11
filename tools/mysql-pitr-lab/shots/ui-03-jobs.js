// 還原紀錄清單、工單細節（還原內容 / 進度 / 匯出檔）、SQL 查詢驗證
const { open, login, shot, BASE } = require('./ui-lib');
const card = (page, text) => page.locator('.card', { has: page.locator('.fw-semibold', { hasText: text }) }).last();
(async () => {
  const { browser, page } = await open();
  await login(page);
  await page.goto(BASE + '/restore/records/');
  await shot(page, '30-records.png');
  for (const [id, p] of [[1, '1'], [2, '2']]) {
    await page.goto(`${BASE}/restore/records/${id}/`);
    await page.waitForTimeout(2500);
    await card(page, '還原內容').screenshot({ path: require('path').join(require('./ui-lib').OUT, `${p}6-summary.png`) });
    await card(page, '進度').screenshot({ path: require('path').join(require('./ui-lib').OUT, `${p}7-progress.png`) });
    if (id === 1) await card(page, '下載匯出檔').screenshot({ path: require('path').join(require('./ui-lib').OUT, '18-exports.png') });
    console.log('job', id, 'shots done');
  }
  // 全庫還原（#2）後：來源（db2）與還原機（db3）各查一次 shop.orders
  const forms = page.locator('form.sql-query');
  for (let i = 0; i < 2; i++) {
    const f = forms.nth(i);
    await f.locator('input[type=password]').fill('ChangeMe_Root_2026');
    await f.locator('textarea').fill("SELECT COUNT(*) AS cnt, SUM(status = 'cancelled') AS cancelled, MAX(id) AS max_id FROM shop.orders");
    await f.locator('button').last().click();
    await page.waitForTimeout(3000);
  }
  await card(page, 'SQL 查詢驗證').screenshot({ path: require('path').join(require('./ui-lib').OUT, '28-sql-verify.png') });
  console.log('sql done');
  await browser.close();
})();
