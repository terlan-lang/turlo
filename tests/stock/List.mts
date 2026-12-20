/** Exercise one bounded subscription per tab with independent sessions. */
import assert from 'node:assert/strict';
import type {Browser} from 'playwright';
export async function checkList(browser: Browser, base: string, sql: (s:string) => string,
                                headers: Record<string,string>, errors: string[]) {
  sql(`CREATE FUNCTION advance_stock() RETURNS trigger LANGUAGE plpgsql AS $$
       BEGIN UPDATE grants_stock SET revision=revision+1 WHERE member_id=coalesce(NEW.member_id,OLD.member_id);
       RETURN NULL; END $$;
       CREATE TRIGGER changed AFTER INSERT OR UPDATE OR DELETE ON products FOR EACH ROW EXECUTE FUNCTION advance_stock();
       INSERT INTO products VALUES ('sku-a','member',true,'A',5,1),('sku-b','member',true,'B',3,1),
         ('sku-c','member',true,'C',1,1),('hidden','other',true,'Hidden',100,1)`);
  const inventory = await browser.newPage({extraHTTPHeaders: headers});
  inventory.setDefaultTimeout(10000);
  inventory.on('pageerror', e => {errors.push(e.message); console.error(e.message.slice(0,200))});
  await inventory.addInitScript(() => {
    const streams: EventSource[] = [];
    Object.assign(window, {streams, EventSource: class extends EventSource {
      constructor(url: string, init?: EventSourceInit) { super(url, init); streams.push(this); }
    }});
  });
  const result = await inventory.goto(base + '/inventory');
  assert.equal(result?.status(), 200);
  const markup = await result!.text();
  assert.equal(markup.match(/<li data-turlo-row/g)?.length, 2);
  assert.equal(await inventory.locator('[ng-app]').count(), 1);
  assert.equal(await inventory.locator('script[src]').count(), 1);
  const lists = inventory.locator('[data-turlo-live]');
  const urls = await lists.evaluateAll(nodes => nodes.map(n => n.getAttribute('data-turlo-live')));
  assert.equal(new Set(urls).size, 2);
  const active = (queries: string) => inventory.waitForFunction(expected =>
    (window as any).streams.filter((s: EventSource) => s.readyState === EventSource.OPEN)
      .map((s: EventSource) => new URL(s.url).search).sort().join(',') === expected, queries);
  await active("?q=A,?q=B");
  assert.equal(await lists.first().getByRole("searchbox").inputValue(), "A");
  assert.equal(await lists.last().getByRole("searchbox").inputValue(), "B");
  await lists.first().getByRole('searchbox').fill('C');
  await lists.last().getByRole('searchbox').fill('B');
  await active('?q=B,?q=C');
  await inventory.waitForFunction(() => Array.from(document.querySelectorAll('li > span'))
    .map(n => n.textContent).join(',') === 'C,B');
  await lists.first().evaluate(node => node.remove());
  await active('?q=B');
  await inventory.waitForFunction(() => (window as any).streams.every((s: EventSource) =>
    s.url.endsWith('?q=B') || s.readyState === EventSource.CLOSED));
  sql("UPDATE products SET quantity=2 WHERE title='B'");
  await inventory.waitForFunction(() => document.querySelector('output')?.textContent === '2');
  await inventory.close();
  sql("UPDATE products SET quantity=3 WHERE title='B'");
  console.log('Composed lists passed: shared root, isolated queries, removal and surviving stream');
  async function tab() {
    const page = await browser.newPage({extraHTTPHeaders: headers});
    page.setDefaultTimeout(10000);
    const feeds: string[] = [];
    page.on('pageerror', e => {errors.push(e.message);console.error(e.message.slice(0,200))});
    page.on('request', r => {if(r.url().includes('/_turlo/live/')) feeds.push(r.url())});
    const stream = page.waitForResponse(r => r.url().includes('/_turlo/live/'));
    const response = await page.goto(base + '/stock');
    assert.equal(response?.status(),200);
    const html = await response!.text();
    assert.equal(html.match(/<li data-turlo-row/g)?.length,2);
    assert.ok(html.indexOf('>A<') >= 0 && html.indexOf('>B<') > html.indexOf('>A<'));
    assert.ok(!/sku-|Hidden/.test(html));
    const initial = await page.locator('[data-turlo-initial]').getAttribute('data-turlo-initial');
    const rows = JSON.parse(Buffer.from(initial!, 'base64url').toString()).data.products;
    assert.deepEqual(rows.map(row => row.title),['A','B']);
    for (const row of rows) {
      assert.deepEqual(Object.keys(row).sort(), ['quantity','title','turlo_key','turlo_url_0']);
      assert.match(row.turlo_url_0,/^\/_turlo\/events\//);
    }
    assert.equal((await stream).status(),200);
    return {page,feeds,firstKey:rows[0].turlo_key};
  }
  const tabs = [await tab(),await tab()];
  assert.notEqual(tabs[0].firstKey,tabs[1].firstKey);
  const order = async (expected:string) => Promise.all(tabs.map(async ({page}) => {
    try {
      await page.waitForFunction(value => Array.from(document.querySelectorAll('li')).map(li =>
        li.querySelector('span')?.textContent + ':' + li.querySelector('output')?.textContent).join() === value,expected);
    } catch (e) {
      console.error('Expected',expected,'saw',await page.locator('li').allTextContents());
      throw e;
    }
  }));
  await order('A:5,B:3');
  const a = tabs[0].page;
  const original = await a.locator('li').nth(1).elementHandle();
  sql("BEGIN; UPDATE products SET quantity=80 WHERE title='C'; SELECT pg_sleep(1.6); ROLLBACK; UPDATE products SET quantity=200 WHERE member_id='other'");
  await a.waitForTimeout(1000);
  await order('A:5,B:3');
  sql("UPDATE products SET quantity=7 WHERE title='B'");
  await order('B:7,A:5');
  assert.ok(await original.evaluate(el => el === document.querySelector('li')));
  sql("UPDATE products SET quantity=0 WHERE title='A'");
  await order('B:7,C:1');
  sql("INSERT INTO products VALUES ('sku-d','member',true,'D',9,1)");
  await order('D:9,B:7');
  assert.ok(await original.evaluate(el => el === document.querySelectorAll('li')[1]));
  async function reserve(index:number, page = a) {
    // Read the acknowledgement as soon as the response arrives. A live
    // update can remove the clicked row before the click promise resolves.
    const [ack] = await Promise.all([
      page.waitForResponse(r => r.request().method() === 'POST' &&
        r.url().startsWith(base + '/_turlo/events/')).then(response => {
          assert.equal(response.status(), 200);
          return response.json();
        }),
      page.locator('li button').nth(index).click()
    ]);
    assert.deepEqual(ack, {reserved:true});
  }
  await reserve(1);
  await order('D:9,B:6');
  assert.equal(sql("SELECT quantity FROM products WHERE code='sku-b'"), '6');
  await reserve(0);
  await order('D:8,B:6');
  sql("BEGIN; DELETE FROM products WHERE title='D'; INSERT INTO products VALUES ('sku-e','member',true,'E',1,1); COMMIT");
  await order('B:6,C:1');
  // The endpoint returns only an acknowledgement. Re-evaluating the ORM
  // predicate must remove the sold-out row in both independently scoped tabs.
  await reserve(1);
  await order('B:6,E:1');
  assert.equal(sql("SELECT quantity FROM products WHERE code='sku-c'"), '0');
  // The replacement occupies C's former position and needs its own bound endpoint.
  await reserve(1, tabs[1].page);
  await order('B:6');
  assert.equal(sql("SELECT quantity FROM products WHERE code='sku-e'"), '0');
  sql("DELETE FROM products WHERE code='sku-e'");
  assert.ok(await original.evaluate(el => el === document.querySelector('li')));
  console.log('Both tabs replaced sold-out C with E, reserved E and preserved the B row');
  sql("UPDATE products SET quantity=0 WHERE member_id='member'");
  await order('');
  sql("UPDATE products SET quantity=4 WHERE title IN ('A','B','C')");
  await order('A:4,B:4');
  for (const {feeds} of tabs) assert.equal(feeds.length,1);
  assert.equal((await tabs[1].page.request.get(tabs[0].feeds[0],{timeout:2000})).status(),403);
  // Both tabs have the same revision. Filtering must still replace their pages.
  const b = tabs[1].page;
  const search = async (page: typeof a, value: string) => {
    const stream = page.waitForResponse(r => r.url().includes('/_turlo/live/') &&
      (new URL(r.url()).searchParams.get('q') ?? '') === value);
    await page.getByRole('searchbox').fill(value);
    assert.equal((await stream).status(), 200);
  };
  const rows = (page: typeof a, expected: string) => page.waitForFunction(value =>
    Array.from(document.querySelectorAll('li')).map(li =>
      li.querySelector('span')?.textContent + ':' + li.querySelector('output')?.textContent).join() === value, expected);
  for (const bad of ['?q=a&q=b', '?q=%00', '?q=' + 'x'.repeat(257), '?scope=other']) {
    assert.equal((await a.request.get(tabs[0].feeds[0]+bad,{timeout:3000})).status(),403);
  }
  await Promise.all([search(a,'c'),search(b,'B')]);
  await Promise.all([rows(a,'C:4'),rows(b,'B:4')]);
  assert.equal(new URL(tabs[0].feeds.at(-1)!).pathname,new URL(tabs[0].feeds[0]).pathname);
  await reserve(0);
  await rows(a,'C:3');
  sql("UPDATE products SET quantity=0 WHERE title='C'");
  await rows(a,'');
  await rows(b,'B:4');
  sql("UPDATE products SET quantity=2 WHERE title='C'");
  await rows(a,'C:2');
  await rows(b,'B:4');
  await search(a,'Hidden');
  await rows(a,'');
  await search(a,'%');
  await rows(a,'');
  await Promise.all([search(a,''),search(b,'')]);
  await order('A:4,B:4');
  console.log('Filtered lists passed: match outside page, independent tabs, row action, sell-out, restock and reset');
  sql("UPDATE grants_stock SET permitted=false WHERE project='shop'; UPDATE products SET quantity=99 WHERE title='C'");
  const blocked = await a.request.get(base+'/inventory');
  assert.equal(blocked.status(),403);
  assert.equal(blocked.headers()['set-cookie'],undefined);
  await a.waitForTimeout(1700);
  await order('A:4,B:4');
  assert.equal((await a.request.get(base+'/stock')).status(),403);
  const denied = a.waitForResponse(r => r.request().method() === 'POST');
  await a.locator('li button').first().click();
  assert.equal((await denied).status(),409);
  assert.equal(sql("SELECT quantity FROM products WHERE title='A'"), '4');
  console.log('Live lists passed: SSR, keyed moves, page boundaries, row actions, isolation, empty page and revocation');
}
