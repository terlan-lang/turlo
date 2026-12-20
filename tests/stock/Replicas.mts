/** Two independent compiled processes behind one browser origin.
 * Pin the two test tabs initially so the writer and subscriber are provably
 * different. Move the first tab to the survivor without moving any files.
 */
import assert from 'node:assert/strict';
import {spawn, execFileSync} from 'node:child_process';
import {once} from 'node:events';
import {mkdirSync} from 'node:fs';
import {createServer, request} from 'node:http';
import {createRequire} from 'node:module';
import {join} from 'node:path';
import {createInterface} from 'node:readline';
const {chromium} = createRequire(import.meta.url)('playwright');
const sql = (statement: string) => execFileSync('docker', ['exec', process.env.TURLO_DB_FIXTURE!,
  'psql', '-XAtq', '-v', 'ON_ERROR_STOP=1', '-U', 'postgres', '-d', 'tasks', '-c', statement], {encoding:'utf8'}).trim();

const children = new Set<ReturnType<typeof spawn>>();
async function stop(child: ReturnType<typeof spawn>) {
  if (child.exitCode !== null || child.signalCode !== null) return;
  const exited = once(child, 'exit');
  child.kill('SIGTERM');
  const timeout = setTimeout(() => child.kill('SIGKILL'), 8000);
  try { await exited; } finally { clearTimeout(timeout); }
}
async function start(name: string) {
  const root = join(process.env.TMPDIR!, name);
  mkdirSync(root);
  const child = spawn(process.argv[2], ['serve','--host','127.0.0.1','--port','0','--shutdown-grace-ms','1000'], {
    env: {...process.env, TERLAN_SERVE_RUNTIME_STATE_ROOT: root, TMPDIR: root},
    stdio: ['ignore','pipe','pipe']
  });
  children.add(child);
  const timeout = setTimeout(() => child.kill('SIGKILL'), 30000);
  try {
    const url = await new Promise<string>((resolve, reject) => {
      child.once('error', reject);
      child.once('exit', (code, signal) => reject(Error('Replica ' + name + ' exited: ' + (signal ?? code))));
      for (const input of [child.stdout, child.stderr]) {
        createInterface({input}).on('line', line => {
          const match = /^terlc serve: (http:\/\/127\.0\.0\.1:\d+)$/.exec(line);
          if (match) resolve(match[1]);
          else if (!line.startsWith('terlc serve:')) console.error(name, line);
        });
      }
    });
    return {child, url, name};
  } finally { clearTimeout(timeout); }
}

let browser;
let proxy: ReturnType<typeof createServer> | undefined;
try {
  sql("INSERT INTO grants_stock VALUES ('member','shop',true,1); " +
      "INSERT INTO products VALUES ('mug','member',true,'Blue mug',7,1)");
  const a = await start('A');
  const b = await start('B');
  assert.notEqual(a.url, b.url);
  let primary = a;
  proxy = createServer((incoming, outgoing) => {
    const target = incoming.headers['x-test-tab'] === 'B' ? b : primary;
    const upstream = request(target.url + incoming.url, {
      method: incoming.method, headers: incoming.headers
    }, response => {
      outgoing.writeHead(response.statusCode!, {...response.headers, 'x-test-replica':target.name});
      outgoing.flushHeaders();
      response.on('error', () => outgoing.destroy());
      response.pipe(outgoing);
    });
    outgoing.on('close', () => upstream.destroy());
    upstream.on('error', () => outgoing.destroy());
    incoming.pipe(upstream);
  });
  proxy.listen(0,'127.0.0.1');
  await once(proxy,'listening');
  const address = proxy.address();
  assert.ok(address && typeof address !== 'string');
  const origin = 'http://127.0.0.1:' + address.port;
  browser = await chromium.launch({executablePath:process.env.CHROMIUM});
  async function tab(name: string) {
    const page = await browser.newPage({extraHTTPHeaders:{
      authorization:'Bearer fixture-member', 'x-test-tab':name
    }});
    page.setDefaultTimeout(15000);
    return page;
  }
  async function load(page, replica: string) {
    const [feed, channel, main] = await Promise.all([
      page.waitForResponse(r => r.url().includes('/_turlo/live/')),
      page.waitForResponse(r => r.url().includes('/_turlo/channel/')),
      page.goto(origin + '/product')
    ]);
    for (const response of [main,feed,channel]) {
      assert.equal(response.status(),200);
      assert.equal(response.headers()['x-test-replica'], replica);
    }
  }
  async function reserve(page, replica: string, status: number) {
    const [reply] = await Promise.all([
      page.waitForResponse(r => r.request().method() === 'POST' && r.url().includes('/_turlo/events/')),
      page.getByRole('button',{name:'Reserve one'}).click()
    ]);
    assert.equal(reply.headers()['x-test-replica'], replica);
    assert.equal(reply.status(),status);
    if (status === 200) assert.deepEqual(await reply.json(), {reserved:true});
  }
  const first = await tab('A');
  const second = await tab('B');
  const quantity = (n: number) => Promise.all([first,second].map(page =>
    page.waitForFunction(value => document.querySelector('output')?.textContent === String(value), n)));
  await load(first,'A');
  await load(second,'B');
  await quantity(7);
  await reserve(second,'B',200);
  await quantity(6);
  await first.waitForFunction(() => document.querySelector('section span')?.textContent === 'Reserved one');
  assert.equal(sql('SELECT revision FROM turlo_topics'),'1');
  console.log('Replica B committed one reservation. Replica A received the new value and event.');
  // The host-backed browser session currently belongs to A. The unrelated
  // process must reject its opaque links even though both read the same DB.
  primary = b;
  const rejected = Promise.all(['live','channel'].map(kind => first.waitForResponse(r =>
    r.url().includes('/_turlo/' + kind + '/') && r.headers()['x-test-replica'] === 'B')));
  const [, reconnects] = await Promise.all([stop(a.child), rejected]);
  for (const response of reconnects) assert.equal(response.status(),403);
  assert.equal(a.child.signalCode,null);
  assert.equal(a.child.exitCode,0);
  await reserve(first,'B',403);
  assert.equal(sql('SELECT quantity FROM products'),'6');
  assert.equal(sql('SELECT revision FROM turlo_topics'),'1');
  console.log('Host-local session boundary confirmed. Survivor rejected both streams and the original POST.');
  await load(first,'B');
  await quantity(6);
  await reserve(first,'B',200);
  await quantity(5);
  assert.equal(sql('SELECT revision FROM turlo_topics'),'2');
  console.log('Reload on B restored both streams and a new endpoint binding. Two reservations committed.');
} finally {
  await browser?.close();
  proxy?.close();
  await Promise.all([...children].map(stop));
}
