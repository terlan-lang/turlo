import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import createClient from 'openapi-fetch';
import { Ajv2020 } from 'ajv/dist/2020.js';
import type { operations, paths } from './api.js';

const baseUrl = process.argv[2];
assert.match(baseUrl, /^http:\/\/127\.0\.0\.1:\d+$/);
const api = createClient<paths>({ baseUrl, redirect: 'manual' });
const spec = JSON.parse(readFileSync('api.json', 'utf8'));
const validator = new Ajv2020();
const params = { path: { id: 1 } };
const download = await api.GET('/reports/{id}', { params, parseAs: 'arrayBuffer' });
assert.equal(download.response.status, 200);
assert.equal(download.response.headers.get('content-type'), 'application/octet-stream');
assert.equal(download.response.headers.get('content-disposition'), 'attachment');
assert.ok(download.data);
assert.deepEqual(new Uint8Array(download.data), Uint8Array.of(0, 255, 128, 65, 10));
const view = await api.GET('/view/{id}', { params, redirect: 'manual' });
assert.equal(view.response.status, 303);
assert.equal(view.response.headers.get('location'), '/reports/1');
const stream = await api.GET('/lines/{id}', { params, parseAs: 'text' });
assert.equal(stream.response.status, 200);
assert.match(stream.response.headers.get('content-type') ?? '', /^text\/plain/);
const lines: operations['reportLines']['responses'][200]['content']['text/plain'] | undefined = stream.data;
assert.equal(lines, 'one\ndivi\n三\n');
for (const [path, response] of [['/reports/{id}', download.response], ['/view/{id}', view.response],
  ['/lines/{id}', stream.response]] as const) {
  const responses = spec.paths[path].get.responses;
  const success = responses[response.status];
  assert.ok(success);
  for (const name of Object.keys(success.headers ?? {})) {
    assert.ok(validator.validate(success.headers[name].schema, response.headers.get(name)));
  }
  if (success.content) {
    assert.ok(success.content[response.headers.get('content-type')!.split(';')[0]]);
  }
  for (const [id, status] of [[2, 404], [0, 422]] as const) {
    const result = await api.GET(path, { params: { path: { id } } });
    assert.equal(result.response.status, status);
    assert.ok(validator.validate(responses[status].content['application/json'].schema, result.error));
    if (status === 404) assert.deepEqual(result.error, { error: 'unknown_report' });
    else assert.deepEqual(result.error, { error: 'invalid_fields', errors: [{ field: 'path.id', code: 'minimum' }] });
  }
}

const summary = '/summary/{id}';
type Summary = operations['summary']['responses'];
type Public = Summary[200]['content']['application/json'];
type Text = Summary[200]['content']['text/plain'];
type Internal = Summary[500]['content']['application/json'];
const expected: Public = { id: 1, title: 'Quarterly' };
const text: Text = expected.title;
const internal: Internal = { error: 'internal_error' };
// @ts-expect-error The internal incident metadata is never a public success property.
type PrivateField = Public['secret'];
// @ts-expect-error Unmapped errors expose one stable public code.
const unsafe: Internal = { error: 'private-diagnostic' };

async function variant(id: number, accept: string, status: number, media: string, expected: unknown) {
  const result = await api.GET(summary, {
    params: { path: { id } }, headers: { Accept: accept, Authorization: 'Bearer private-token' }, parseAs: 'text',
  });
  const response = result.response;
  assert.equal(response.status, status, accept);
  assert.equal(response.headers.get('vary'), 'Accept');
  const contract = spec.paths[summary].get.responses[status];
  assert.ok(contract);
  for (const name of Object.keys(contract.headers ?? {})) {
    assert.ok(validator.validate(contract.headers[name].schema, response.headers.get(name)), name);
  }
  if (status === 406) {
    assert.equal(contract.content, undefined);
    assert.ok(!result.error);
    return;
  }
  assert.equal(response.headers.get('content-type')?.split(';')[0], media);
  if (status === 503) assert.equal(response.headers.get('retry-after'), '30');
  const raw = response.ok ? result.data : result.error;
  const body = media === 'application/json' && typeof raw === 'string' ? JSON.parse(raw) : raw;
  assert.ok(validator.validate(contract.content[media].schema, body), JSON.stringify(validator.errors));
  assert.deepEqual(body, expected);
}

const json = 'application/json';
const plain = 'text/plain';
await variant(1, '*/*', 200, json, expected);
await variant(1, 'text/*;q=0.8, application/json;q=0.5', 200, plain, text);
await variant(1, 'application/json;q=0, */*;q=1', 200, plain, text);
await variant(1, 'text/plain;q=0, */*', 200, json, expected);
await variant(1, 'text/plain;q=0.500, application/json;q=0.501', 200, json, expected);
await variant(1, 'text/plain;q=1.2, application/json;q=0', 406, '', null);
await variant(4, 'image/png', 406, '', null);
await variant(0, plain, 422, plain, 'invalid_request');
await variant(2, plain, 404, plain, 'unknown_report');
await variant(2, json, 404, json, { error: 'unknown_report' });
await variant(3, plain, 503, plain, 'busy');
await variant(3, json, 503, json, { error: 'busy' });
await variant(4, json, 500, json, internal);
await variant(4, plain, 500, plain, 'internal_error');
const log = readFileSync(process.env.TURLO_INCIDENT_LOG!, 'utf8');
assert.ok(!log.includes('private-'));
const events = log.trim().split('\n').map(line => JSON.parse(line));
assert.deepEqual(events.map(e => [e.operation, e.status, e.code]), [
  ['summary', 503, 'busy'], ['summary', 503, 'busy'],
  ['summary', 500, 'internal_error'], ['summary', 500, 'internal_error'],
]);
for (const event of events) {
  assert.deepEqual(Object.keys(event).sort(), ['code', 'operation', 'request_id', 'status']);
  assert.equal(typeof event.request_id, 'string');
}
console.log('Generated client verified files, redirects, streams, negotiation, redaction and incident reporting');
