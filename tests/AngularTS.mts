/** Check the generated AngularTS router and model against the real service and a controlled list response. */
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const { chromium } = createRequire(import.meta.url)('playwright');
const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
try {
  const page = await browser.newPage();
  page.setDefaultTimeout(8000);
  const errors: string[] = [];
  page.on('pageerror', error => errors.push(error.message));
  // AngularTS requires HTTPS for authenticated requests. Forward the test
  // origin's public assets and health check to the packaged loopback server.
  await page.route('https://turlo.test/**', async route => {
    const path = new URL(route.request().url()).pathname;
    if (path.startsWith('/projects/') || path === '/__terlan/reload') return route.fulfill({ status: 204 });
    const response = await page.request.get(process.argv[2] + path);
    await route.fulfill({ response });
  });
  await page.goto('https://turlo.test/');
  await page.getByRole('status').filter({ hasText: 'Shop connected' }).waitFor();
  await page.getByRole('link', { name: 'Widget' }).click();
  await page.waitForURL('**/ui/widgets');
  await page.getByRole('columnheader', { name: 'quantity' }).waitFor();
  let authorization = '';
  await page.route('**/projects/demo/widgets', route => {
    authorization = route.request().headers()['authorization'];
    return route.fulfill({ json: { data: [{ code: 'w1', name: 'Blue mug', quantity: 4, active: true, revision: 2 }] } });
  });
  await page.getByLabel('Access token').fill('fixture');
  await page.getByLabel('Project').fill('..');
  await page.getByRole('button', { name: 'Load records' }).click();
  await page.getByRole('alert').filter({ hasText: 'Enter a project' }).waitFor();
  await page.getByLabel('Project').fill('demo');
  await page.getByRole('button', { name: 'Load records' }).click();
  await page.getByRole('cell', { name: 'Blue mug' }).waitFor();
  assert.equal(authorization, 'Bearer fixture');
  await page.getByLabel('Project').fill('other');
  await page.getByLabel('Project').blur();
  await page.getByRole('cell', { name: 'Blue mug' }).waitFor({ state: 'detached' });
  const pending = page.waitForRequest('**/projects/other/widgets');
  const delayed = Promise.withResolvers<void>();
  await page.route('**/projects/other/widgets', async route => {
    await delayed.promise;
    await route.fulfill({ json: { data: [{ code: 'hidden', name: 'Stale record' }] } });
  });
  const load = page.getByRole('button', { name: 'Load records' });
  await load.click();
  await pending;
  await page.getByLabel('Access token').fill('replacement');
  await page.getByLabel('Access token').blur();
  delayed.resolve();
  await page.waitForFunction(() => !document.querySelector('form button')?.hasAttribute('disabled'));
  assert.equal(await page.getByRole('cell', { name: 'Stale record' }).count(), 0);
  await page.getByRole('link', { name: 'Brand' }).click();
  await page.waitForURL('**/ui/brands');
  await page.getByRole('heading', { name: 'Brand' }).waitFor();
  assert.equal(await page.getByRole('columnheader', { name: 'quantity' }).count(), 0);
  assert.equal(await page.getByLabel('Access token').inputValue(), '');
  await page.goBack();
  await page.getByRole('heading', { name: 'Widget' }).waitFor();
  assert.deepEqual(errors, []);
  console.log('AngularTS health, shared catalog, resource routing, input checks, stale responses and Back passed');
} finally {
  await browser.close();
}
