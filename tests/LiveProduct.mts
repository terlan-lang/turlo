/** Exercise the external view and Turlo's declarative browser entry in the actual example. */
import assert from 'node:assert/strict';
import {createRequire} from 'node:module';
const {chromium} = createRequire(import.meta.url)('playwright');
const browser = await chromium.launch({executablePath: process.env.CHROMIUM});
try {
  const visitor = await browser.newContext();
  const other = await browser.newContext();
  const errors: string[] = [];
  async function open(context: typeof visitor) {
    const page = await context.newPage();
    page.setDefaultTimeout(10000);
    page.on('pageerror', error => errors.push(error.message));
    const feed = page.waitForResponse(r => r.url().includes('/_turlo/live/'));
    await page.goto(process.argv[2] + '/product?title=%7B%7B3%2B4%7D%7D');
    assert.equal((await feed).status(), 200);
    assert.equal(await page.locator('h1').textContent(), '{{3+4}}');
    await page.getByText('In stock: 7').waitFor();
    return page;
  }
  const a = await open(visitor);
  const b = await open(visitor);
  const isolated = await open(other);
  await a.getByLabel('Compact view').check();
  await a.getByRole('button', {name:'Reserve one'}).click();
  await a.getByText('Reserved one').waitFor();
  for (const page of [a,b]) await page.getByText('In stock: 6').waitFor();
  assert.equal(await a.getByLabel('Compact view').isChecked(), true);
  assert.equal(await isolated.getByText('In stock: 7').isVisible(), true);
  assert.deepEqual(errors, []);
  console.log('Product card passed in two tabs with independent visitor stock and preserved local state');
} finally {
  await browser.close();
}
