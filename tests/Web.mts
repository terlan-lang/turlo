/** Check the generated React and Bootstrap page against the packaged Turlo service. */
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const { chromium } = createRequire(import.meta.url)('playwright');
const origin = process.argv[2];
const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
try {
  const page = await browser.newPage();
  const status = page.getByRole('status');
  const retry = page.getByRole('button', { name: 'Check again' });
  await page.goto(origin);
  await status.filter({ hasText: 'API connected' }).waitFor();
  assert.equal(await retry.evaluate(el => getComputedStyle(el).getPropertyValue('--bs-btn-bg').trim()), '#0d6efd');
  assert.equal(await page.locator('#app').evaluate(el => getComputedStyle(el).maxWidth), '672px');

  await page.route('**/health', route => route.fulfill({ status: 503 }), { times: 1 });
  await retry.click();
  await status.filter({ hasText: 'API unavailable' }).waitFor();
  await retry.click();
  await status.filter({ hasText: 'API connected' }).waitFor();
  for (const path of ['/frontend/main.jsx', '/package.json']) {
    assert.equal((await page.request.get(origin + path)).status(), 404);
  }
  console.log('React, Bootstrap, local styles and API recovery passed');
} finally {
  await browser.close();
}
