/** Exercise the browser-facing streaming protocols with the Node 24 WebSocket and fetch clients. */
import assert from 'node:assert/strict';
import { once } from 'node:events';
import { get } from 'node:http';
import { randomBytes } from 'node:crypto';
import { setTimeout as delay } from 'node:timers/promises';

const base = process.argv[2] + '/updates/';
const headers = { authorization: 'Bearer turlo-live-test' };
const sockets = new Set<WebSocket>();
const deadline = AbortSignal.timeout(20000);
const failures: unknown[] = [];

/** Inspect admission status before any WebSocket protocol handoff. */
function upgradeStatus(authorized: boolean): Promise<number> {
  return new Promise((resolve, reject) => {
    const request = get(base + 'alpha/socket', {signal: deadline, headers: {
      ...(authorized ? headers : {}),
      Connection: 'Upgrade', Upgrade: 'websocket',
      'Sec-WebSocket-Version': '13', 'Sec-WebSocket-Key': randomBytes(16).toString('base64')
    }}, response => {
      response.resume();
      resolve(response.statusCode!);
    });
    request.on('upgrade', (_, socket) => { socket.destroy(); resolve(101); });
    request.on('error', reject);
  });
}

/** Retain all peer messages from open onward, including unexpected cross-topic deliveries. */
async function connect(project: string) {
  const socket = new WebSocket(base.replace('http:', 'ws:') + project + '/socket', { headers });
  sockets.add(socket);
  const frames: unknown[] = [];
  socket.onmessage = event => frames.push(JSON.parse(event.data));
  socket.onerror = event => failures.push(event);
  await Promise.race([
    once(socket, 'open', {signal: deadline}),
    once(socket, 'error', {signal: deadline}).then(() => { throw Error('upgrade failed for ' + project); })
  ]);
  return { socket, frames };
}

/** Wait for the close handshake so a replacement can compete for the same slot. */
async function leave(socket: WebSocket) {
  const closed = once(socket, 'close', { signal: deadline });
  socket.close();
  await closed;
  sockets.delete(socket);
}

/** Extract exactly one line of JSON from an SSE data event, independent of HTTP chunk boundaries. */
async function event(reader: ReadableStreamDefaultReader<string>) {
  let text = '';
  while (!text.includes('\n\n')) {
    const next = await reader.read();
    assert(!next.done, 'unexpected SSE disconnect');
    text += next.value;
  }
  assert.match(text, /^data: [^\n]+\n\n$/);
  return JSON.parse(text.slice(6));
}

/** Await asynchronous transport callbacks without using a fixed delivery latency. */
async function until(predicate: () => boolean) {
  while (!predicate()) await delay(10, undefined, {signal: deadline});
}

try {
  assert.equal((await fetch(base + 'alpha/events', {signal: deadline})).status, 401);
  assert.equal(await upgradeStatus(false), 401);
  const a = await connect('alpha');
  const b = await connect('alpha');
  const other = await connect('beta');
  const response = await fetch(base + 'alpha/events', {headers, signal: deadline});
  assert.equal(response.status, 200);
  assert.match(response.headers.get('content-type')!, /text\/event-stream/);
  const reader = response.body!.pipeThrough(new TextDecoderStream()).getReader();
  const full = await fetch(base + 'alpha/events', {headers, signal: deadline});
  assert.equal(full.status, 503);
  await full.body?.cancel();
  assert.equal(await upgradeStatus(true), 503);
  console.log('Unauthorized connections rejected and shared capacity enforced');
  a.socket.send('invalid');
  a.socket.send('{"title":"  "}');
  a.socket.send(JSON.stringify({title: '  café  ', project: 'beta', secret: 'private'}));
  const first = { project: 'alpha', version: 1, title: 'café' };
  assert.deepEqual(await event(reader), first);
  await until(() => a.frames.length >= 1 && b.frames.length >= 1);
  assert.deepEqual(a.frames, [first]);
  assert.deepEqual(b.frames, [first]);
  other.socket.send('{"title":"separate"}');
  await until(() => other.frames.length >= 1);
  assert.deepEqual(other.frames, [{project: 'beta', version: 1, title: 'separate'}]);
  await leave(b.socket);
  const c = await connect('alpha');
  c.socket.send('{"title":"again"}');
  const second = {project: 'alpha', version: 1, title: 'again'};
  assert.deepEqual(await event(reader), second);
  await until(() => a.frames.length >= 2 && c.frames.length >= 1);
  assert.deepEqual(c.frames, [second]);
  assert.deepEqual(a.frames, [first, second]);
  await reader.cancel();
  let replacement;
  do {
    await delay(25, undefined, {signal: deadline});
    replacement = await fetch(base + 'alpha/events', {headers, signal: deadline});
    if (replacement.status === 503) await replacement.body?.cancel();
  } while (replacement.status === 503);
  assert.equal(replacement.status, 200);
  await replacement.body!.cancel();
  assert.deepEqual(failures, []);
  console.log('Typed WebSocket and SSE fan-out, isolation, validation, disconnect and rejoin passed');
} finally {
  for (const socket of sockets) socket.close();
}
