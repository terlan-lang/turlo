/** Transport integration for two isolated packaged servers and a shared PostgreSQL feed. */
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { spawn, execFileSync } from 'node:child_process';
import { createHash, randomBytes } from 'node:crypto';
import { mkdirSync } from 'node:fs';
import { get } from 'node:http';
import { setTimeout as delay } from 'node:timers/promises';

const [vm, image, root] = process.argv.slice(2);
const reader = randomBytes(32).toString('hex');
const writer = randomBytes(32).toString('hex');
const hash = (token: string) => createHash('sha256').update(token).digest('hex');
const headers = {authorization: 'Bearer ' + reader};
const deadline = AbortSignal.timeout(60000);
const servers: ReturnType<typeof spawn>[] = [];
const sockets: WebSocket[] = [];
let log = '';

async function server(instance: string) {
  const state = root + '/' + instance;
  mkdirSync(state, {recursive: true});
  const child = spawn('_build/bin/orders', ['--host','127.0.0.1','--port','0','--shutdown-grace-ms','500'], {
    env: {...process.env, TERLAN_SERVE_RUNTIME_STATE_ROOT: state, TURLO_READER_SHA256: hash(reader), TURLO_WRITER_SHA256: hash(writer)}
  });
  servers.push(child);
  let output = '';
  const collect = (data: Buffer) => { output += data; log += data; };
  child.stdout.on('data', collect);
  child.stderr.on('data', collect);
  for (;;) {
    const match = output.match(/terlc serve: (http:\/\/127\.0\.0\.1:\d+)\r?\n/);
    if (match) return match[1] + '/orders';
    assert.equal(child.exitCode, null, output);
    await delay(20, undefined, {signal: deadline});
  }
}

function worker(...args: string[]) {
  execFileSync(vm, ['run', image, '--script-eval', '--', ...args], {
    timeout: 16000, env: {...process.env, TURLO_RELAY_TOKEN: writer}
  });
}

function relay(base: string, instance: string) {
  worker('relay', base.replace('http:', 'ws:') + '/publish', instance);
}

function status(url: string, token: string): Promise<number> {
  return new Promise((resolve, reject) => {
    const request = get(url, {signal: deadline, headers: {
      authorization: 'Bearer ' + token, Connection: 'Upgrade', Upgrade: 'websocket',
      'Sec-WebSocket-Version': '13', 'Sec-WebSocket-Key': randomBytes(16).toString('base64')
    }}, response => { response.resume(); resolve(response.statusCode!); });
    request.on('upgrade', (_, socket) => { socket.destroy(); resolve(101); });
    request.on('error', reject);
  });
}

async function listen(base: string) {
  const socket = new WebSocket(base.replace('http:', 'ws:') + '/socket', {headers});
  const frames: unknown[] = [];
  sockets.push(socket);
  socket.onmessage = event => frames.push(JSON.parse(event.data));
  await once(socket, 'open', {signal: deadline});
  return {socket, frames};
}

const changes = (url: string, cursor: number) => fetch(url + '/changes?since=' + cursor, {headers, signal: deadline});
const frame = (revision: number, code: string) => ({revision: String(revision), data: {code}});

try {
  const a = await server('east');
  const b = await server('west');
  assert.equal(await status(a + '/publish', reader), 401);
  assert.equal(await status(b + '/socket', writer), 401);
  assert.equal((await fetch(a + '/changes?since=0', {signal: deadline})).status, 401);
  assert.equal((await fetch(b + '/events', {signal: deadline})).status, 401);
  assert.equal((await changes(a, -1)).status, 422);
  const east = await listen(a);
  const west = await listen(b);
  const events = await fetch(b + '/events', {headers, signal: deadline});
  assert.equal(events.status, 200);
  const stream = events.body!.pipeThrough(new TextDecoderStream()).getReader();
  east.socket.send(JSON.stringify(frame(1, 'forged')));
  relay(a, 'east');
  while (!east.frames.length) await delay(10, undefined, {signal: deadline});
  assert.deepEqual(east.frames, [frame(1, 'one')]);
  assert.deepEqual(west.frames, []);
  relay(b, 'west');
  let data = '';
  while (!data.includes('\n\n')) {
    const chunk = await stream.read();
    assert(!chunk.done);
    data += chunk.value;
  }
  assert.deepEqual(JSON.parse(data.slice(6)), frame(1, 'one'));
  while (!west.frames.length) await delay(10, undefined, {signal: deadline});
  assert.deepEqual(west.frames, [frame(1, 'one')]);
  await stream.cancel();
  east.socket.close();
  await once(east.socket, 'close', {signal: deadline});
  worker('commit', 'two');
  relay(a, 'east');
  const again = await listen(a);
  assert.equal(await status(a + '/socket', 'denied'), 401);
  const missed = await changes(a, 1);
  assert.match(missed.headers.get('cache-control')!, /no-store/);
  assert.deepEqual(await missed.json(), frame(2, 'two'));
  assert.equal((await changes(a, 2)).status, 204);
  worker('commit', 'three');
  worker('commit', 'four');
  relay(a, 'east');
  relay(b, 'west');
  while (west.frames.length < 2 || !again.frames.length) await delay(10, undefined, {signal: deadline});
  assert.deepEqual(west.frames[1], {revision:'4', reset:true});
  assert.deepEqual(again.frames, [frame(3, 'three')]);
  assert.deepEqual(await (await changes(a, 1)).json(), {revision:'4', reset:true});
  assert.deepEqual(await (await changes(b, 3)).json(), frame(4, 'four'));
  console.log('Two servers, guarded publication, WS and SSE delivery, replay and retention reset passed');
} catch (error) {
  console.error(log.slice(-2400));
  throw error;
} finally {
  for (const socket of sockets) socket.close();
  for (const server of servers) if (server.exitCode === null) server.kill();
}
