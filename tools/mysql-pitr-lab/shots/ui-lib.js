// PITR 管理後台截圖共用：登入（帳密 + 2FA）、截圖存到 assets/img/posts/mysql-pitr-automation/
const { chromium } = require('playwright');
const { execSync } = require('child_process');
const path = require('path');
const LAB = path.resolve(__dirname, '..');
const OUT = path.resolve(LAB, '../../assets/img/posts/mysql-pitr-automation');
const BASE = 'http://127.0.0.1:8000';
const token = () => execSync(`docker compose exec -T ctl python -c "from django_otp.oath import totp; print('%06d' % totp(bytes.fromhex('3132333435363738393031323334353637383930')))"`, { cwd: LAB }).toString().trim();
async function open() {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 }, deviceScaleFactor: 2, locale: 'zh-TW', timezoneId: 'Asia/Taipei' });
  page.on('dialog', (d) => { console.log('dialog:', d.message()); d.accept(); });
  return { browser, page };
}
async function login(page, shots = false) {
  await page.goto(BASE + '/accounts/login/');
  await page.fill('#id_username', 'dba');
  await page.fill('#id_password', 'ChangeMe_Admin_2026');
  if (shots) await shot(page, '01-login.png');
  await page.locator('form button').first().click();
  await page.waitForLoadState('networkidle');
  // 同一組驗證碼不能用兩次（django-otp 防重放）：還在 2FA 頁就等下一個 30 秒週期再輸入
  for (let i = 0; i < 4; i++) {
    const otp = page.locator('input[name=otp_token], input[name=token], input[autocomplete=one-time-code]').first();
    await otp.fill(token());
    if (shots && i === 0) await shot(page, '02-login-2fa.png');
    await page.locator('form button').first().click();
    await page.waitForLoadState('networkidle');
    if (!page.url().includes('/2fa')) break;
    await page.waitForTimeout(31000 - (Date.now() % 30000));
  }
  await page.waitForLoadState('networkidle');
}
async function shot(page, name, opts = {}) {
  await page.screenshot({ path: path.join(OUT, name), ...opts });
  console.log('shot', name);
}
module.exports = { open, login, shot, BASE, OUT, LAB };
