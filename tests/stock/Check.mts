/** Exercise generated SSE bindings with independent browser sessions and a real transactional writer. */
import {createServer} from 'node:http';
import {writeFileSync,renameSync,unlinkSync} from 'node:fs';
import {checkList} from "./List.mts";
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
const { chromium } = createRequire(import.meta.url)('playwright');
const base = process.argv[2];
const sql = (statement: string) => execFileSync('docker', ['exec', process.env.TURLO_DB_FIXTURE!,
  'psql', '-XAtq', '-v', 'ON_ERROR_STOP=1', '-U', 'postgres', '-d', 'tasks', '-c', statement], {encoding:'utf8'}).trim();
sql("INSERT INTO grants_stock VALUES ('member','shop',true,1),('other','elsewhere',true,1); " +
    "INSERT INTO products VALUES ('mug','member',true,'Blue mug',7,9007199254740992)");
const browser = await chromium.launch({executablePath: process.env.CHROMIUM});
try {
  const errors: string[] = [];
  const headers = { authorization: 'Bearer fixture-member' };
  await checkCatalog(headers, errors);
  async function tab(count=7) {
    const page = await browser.newPage({extraHTTPHeaders: headers});
    page.setDefaultTimeout(10000);
    page.on('pageerror', error => { errors.push(error.message); console.error(error.message.slice(0,250)); });
    page.on('console', msg => { if (msg.type() === 'error') console.error(msg.text().slice(0,160)); });
    await page.addInitScript(() => {
      const sources: EventSource[] = [];
      Object.assign(window, {sources,EventSource:class extends EventSource {
        constructor(url:string) {
          super(url);
          if (url.includes('/_turlo/channel/')) sources.push(this);
        }
      }});
    });
    const stream = page.waitForResponse(r => r.url().includes('/_turlo/live/'));
    stream.catch(() => {});
    const response = await page.goto(base + '/product');
    assert.equal(response.status(), 200);
    const html = await response.text();
    assert.ok(!html.includes('private'));
    const initial = await page.locator('[data-turlo-initial]').getAttribute('data-turlo-initial');
    assert.deepEqual(JSON.parse(Buffer.from(initial, 'base64url').toString()), {
      revision:String(9007199254740992n+BigInt(7-count)), data:{title:'Blue mug', quantity:count}
    });
    const feed = await stream;
    assert.equal(feed.status(), 200);
    assert.match(feed.headers()['content-type'], /^text\/event-stream/);
    return {page, feed:feed.url()};
  }
  const a = await tab();
  const b = await tab();
  const guest = await browser.newPage();
  assert.equal((await guest.request.get(base + '/product')).status(),403);
  assert.equal((await guest.request.get(a.feed, {headers})).status(),403);
  assert.equal((await b.page.request.get(a.feed)).status(),403);
  const quantity = async (n: number) => Promise.all([a,b].map(async ({page}) => {
    await page.waitForFunction(value => document.querySelector('p')?.textContent?.trim() === 'In stock: '+value &&
      document.querySelector('output')?.textContent?.trim() === String(value), n);
    assert.equal(await page.locator('h1').textContent(), 'Blue mug');
  }));
  await quantity(7);
  const write = a.page.waitForResponse(r => r.request().method() === 'POST');
  await a.page.getByRole('button', {name:'Reserve one'}).click();
  assert.deepEqual(await (await write).json(), {reserved:true});
  await quantity(6);
  sql('BEGIN; UPDATE products SET quantity=0, revision=revision+1; SELECT pg_sleep(1.6); ROLLBACK');
  await a.page.waitForTimeout(1750);
  await quantity(6);
  await a.page.waitForFunction(() => Array.from(document.querySelectorAll('section span')).filter(el => el.textContent === 'Reserved one').length === 2);
  const channel = await a.page.evaluate(() => window.sources[0].url);
  assert.equal((await b.page.request.get(channel)).status(),403);
  assert.equal(await a.page.evaluate(() => window.sources.length),1);
  const fresh = await tab(6);
  const historical = await fresh.page.evaluate(() => window.sources[0].url.replace('since=1','since=0'));
  assert.equal((await fresh.page.request.get(historical)).status(),403);
  await fresh.page.waitForTimeout(1200);
  assert.deepEqual(await fresh.page.locator('section span').allTextContents(),['','']);
  assert.equal(await fresh.page.locator('output').textContent(),'6');
  await fresh.page.close();
  await a.page.getByLabel('Hide first').check();
  await a.page.waitForFunction(() => document.querySelectorAll('section').length === 1);
  await a.page.getByLabel('Hide first').uncheck();
  await a.page.waitForFunction(() => document.querySelectorAll('section').length === 2);
  await a.page.getByLabel('Hide second').check();
  await a.page.waitForFunction(() => document.querySelectorAll('section').length === 1);
  await a.page.evaluate(() => {
    const span = document.querySelector('section span')!;
    span.textContent = 'waiting';
    window.sources[0].dispatchEvent(new MessageEvent('message',{lastEventId:'1',data:JSON.stringify({revision:'1',data:{message:'replay'}})}));
  });
  await a.page.waitForTimeout(200);
  assert.equal(await a.page.locator('section span').textContent(),'waiting');
  sql("ALTER TABLE turlo_frames ADD CONSTRAINT reject_event CHECK (revision < 2)");
  const failure = a.page.waitForResponse(r => r.request().method() === 'POST');
  await a.page.getByRole('button',{name:'Reserve one'}).click();
  assert.equal((await failure).status(),503);
  sql('ALTER TABLE turlo_frames DROP CONSTRAINT reject_event');
  assert.equal(sql('SELECT quantity FROM products'),'6');
  assert.equal(sql('SELECT revision FROM turlo_topics'),'1');
  assert.equal(await a.page.locator('section span').textContent(),'waiting');
  const again = b.page.waitForResponse(r => r.request().method() === 'POST');
  await b.page.getByRole('button',{name:'Reserve one'}).click();
  assert.equal((await again).status(),200);
  assert.equal(sql('SELECT revision FROM turlo_topics'),'2');
  assert.ok(!sql('SELECT frame FROM turlo_frames').includes('mug'));
  await a.page.waitForFunction(() => document.querySelector('section span')?.textContent === 'Reserved one');
  await a.page.getByLabel('Hide first').check();
  await a.page.waitForFunction(() => window.sources[0].readyState === 2);
  console.log('Live event delivery, session isolation, replay, rollback, fresh tab and teardown passed');
  await quantity(5);
  await b.page.evaluate(() => window.dispatchEvent(new PageTransitionEvent("pagehide")));
  sql("UPDATE products SET quantity=4, revision=revision+1");
  await a.page.waitForFunction(() => document.querySelector("output")?.textContent === "4");
  assert.equal(await b.page.locator("output").textContent(), "5");
  const resumed = b.page.waitForResponse(b.feed);
  await b.page.evaluate(() => window.dispatchEvent(new PageTransitionEvent("pageshow")));
  assert.equal((await resumed).status(), 200);
  await quantity(4);
  // Hold the winning write briefly so both sessions can target the last item.
  sql(`UPDATE products SET quantity=1, revision=revision+1;
       CREATE FUNCTION hold_last() RETURNS trigger LANGUAGE plpgsql AS $$
       BEGIN PERFORM pg_sleep(0.35); RETURN NEW; END $$;
       CREATE TRIGGER hold_last BEFORE UPDATE ON products FOR EACH ROW EXECUTE FUNCTION hold_last()`);
  // Both original buttons must remain usable after the failed publication and page resume.
  assert.equal(await a.page.getByRole('button').textContent(), 'Reserve one');
  await quantity(1);
  const before = BigInt(sql("SELECT revision FROM products WHERE code='mug'"));
  const buyers = [a.page, b.page].map(async page => {
    const [reply] = await Promise.all([
      page.waitForResponse(r => r.request().method() === 'POST'),
      page.getByRole('button',{name:'Reserve one'}).click()
    ]);
    return reply.status();
  });
  assert.deepEqual((await Promise.all(buyers)).sort(), [200,409]);
  sql('DROP TRIGGER hold_last ON products; DROP FUNCTION hold_last()');
  assert.equal(sql("SELECT quantity FROM products WHERE code='mug'"),'0');
  assert.equal(BigInt(sql("SELECT revision FROM products WHERE code='mug'")), before + 1n);
  assert.equal(sql('SELECT revision FROM turlo_topics'),'3');
  await quantity(0);
  for (const {page} of [a,b]) assert.equal(await page.getByRole('button').textContent(), 'Reserve one');
  console.log('Concurrent reservations passed: one winner, one conflict, one revision and one publication');
  sql('UPDATE products SET permitted=false, quantity=3, revision=revision+1');
  await a.page.waitForTimeout(2100);
  await quantity(0);
  assert.equal((await a.page.request.get(a.feed, {timeout:3000})).status(),403);
  await a.page.close(); await b.page.close();
  await checkList(browser,base,sql,headers,errors);
  assert.deepEqual(errors, []);
  console.log('Live records passed: two authorized tabs, session isolation, commit, rollback, external writes, recovery and revocation');
} finally {
  await browser.close();
}

/** Serve a second backend with different field names, credentials and ordering. */
async function checkCatalog(headers: Record<string,string>, errors: string[]) {
  const mug = {id:'private-mug', label:'Mug', available:5};
  const cup = {id:'private-cup', label:'Cup', available:3};
  let snapshot = {version:1, rows:[mug,cup]};
  let allowed = true;
  const service = createServer((req,res) => {
    if (!allowed || req.url !== '/stock' || req.headers.authorization !== 'Bearer fixture-service') {
      res.writeHead(403).end();
      return;
    }
    res.setHeader('Content-Type','application/json');
    res.end(JSON.stringify(snapshot));
  });
  await new Promise<void>(resolve => service.listen(0, '127.0.0.1', resolve));
  try {
    const address = service.address();
    assert.ok(address && typeof address !== 'string');
    // Test-only consumer. The served application can read snapshots but has no process worker for curl.
    const file = process.env.TURLO_DB_CATALOG_ROOT! + '/catalog.json';
    const materialize = async () => {
      const reply = await fetch('http://127.0.0.1:' + address.port + '/stock', {
        headers:{authorization:'Bearer fixture-service'}
      });
      if (reply.status === 403) {
        unlinkSync(file);
        return;
      }
      assert.equal(reply.status,200);
      writeFileSync(file+'.new',await reply.text());
      renameSync(file+'.new',file);
    };
    await materialize();
    assert.equal((await fetch(base+'/remote')).status,403);
    const tab = async () => {
      const page = await browser.newPage({extraHTTPHeaders: headers});
      page.setDefaultTimeout(10000);
      page.on('pageerror', e => errors.push(e.message));
      const stream = page.waitForResponse(r => r.url().includes('/_turlo/live/'));
      void stream.catch(() => {}); // Keep the navigation error if the stream never opens.
      const result = await page.goto(base+'/remote');
      assert.equal(result?.status(),200,result?.status() === 200 ? undefined : await result?.text());
      const html = await result!.text();
      assert.doesNotMatch(html,/private-|fixture-service|catalog[.]json/);
      assert.match(html,/data-turlo-row/);
      const feed = await stream;
      assert.equal(feed.status(),200);
      await page.waitForSelector('li:not([data-turlo-row])');
      return {page,url:feed.url()};
    };
    const a = await tab(), b = await tab();
    const original = await a.page.locator('li').nth(1).elementHandle();
    snapshot = {version:2,rows:[{...cup,available:7},mug]};
    await materialize();
    for (const {page} of [a,b]) await page.waitForFunction(() => document.querySelector('output')?.textContent === '7');
    assert.ok(await original.evaluate(el => el === document.querySelector('li')));
    // A lagging replica must not regress an already-mounted page.
    snapshot = {version:1,rows:[cup]};
    await materialize();
    await a.page.waitForTimeout(1700);
    for (const {page} of [a,b]) assert.equal(await page.locator('output').first().textContent(),'7');
    snapshot = {version:3,rows:[mug]};
    await materialize();
    const late = await tab();
    for (const {page} of [a,b,late]) {
      await page.waitForFunction(() => document.querySelectorAll('li').length === 1);
      assert.equal(await page.locator('output').textContent(),'5');
    }
    // Filter the remote source before its two-row page boundary. Preserve URL metacharacters.
    const extra = {id:'private-tea',label:'Tea & Cake + Café',available:1};
    snapshot = {version:4,rows:[mug,cup,extra]};
    await materialize();
    await b.page.waitForFunction(() => document.querySelectorAll('li').length === 2);
    await a.page.getByRole('searchbox').fill('tea & cake + café');
    await a.page.waitForFunction(() => document.querySelector('output')?.textContent === '1');
    assert.equal(await a.page.locator('li span').first().textContent(),extra.label);
    assert.equal(await b.page.locator('li').count(),2);
    snapshot = {version:5,rows:[mug,mug]};
    await materialize();
    assert.equal((await a.page.request.get(base+'/remote')).status(),403);
    allowed = false;
    snapshot = {version:6,rows:[cup]};
    await materialize();
    for (const {page,url} of [a,b,late]) {
      assert.equal((await page.request.get(url,{timeout:5000})).status(),403);
      await page.close();
    }
    console.log('Same StockList passed with materialized HTTP catalog, reorder, removal, late join, duplicate keys and revocation');
  } finally {
    service.close();
  }
}
