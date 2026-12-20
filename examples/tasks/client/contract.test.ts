import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { Ajv2020 } from 'ajv/dist/2020.js';
import { tasksClient } from './client.ts';
import type { operations } from './_build/api.js';

const base = process.argv[2];
assert.match(base, /^http:\/\/127\.0\.0\.1:\d+$/);
const token = 'turlo-http-test-credential';
const api = tasksClient(base, token);
const project = { path: { project: 'alpha' } };
const document = JSON.parse(readFileSync(new URL('./_build/openapi.json', import.meta.url), 'utf8'));
const validator = new Ajv2020();

type Invalid = operations['createTask']['responses'][422]['content']['application/json'];

/** Compile-only checks fail when generated types silently loosen the public contract. */
function checkTypes(problem: Invalid) {
  if (problem.error !== 'expected_object') {
    const field: 'title' = problem.field;
    assert.equal(field, 'title');
  }
  // @ts-expect-error The project path parameter is required.
  api.POST('/projects/{project}/tasks', { body: { title: 'new' } });
  // @ts-expect-error Notes and tasks accept different properties.
  api.POST('/projects/{project}/notes/preview', { params: project, body: { title: 'new' } });
  // @ts-expect-error The decoder has a finite set of error codes.
  const unknown: Invalid = { error: 'anything' };
  // @ts-expect-error A field-specific error must identify the offending field.
  const missing: Invalid = { error: 'blank_field' };
}

/** Check the declared status, media type, exact response schema and fixed headers. */
async function verify(path: string, response: Response, status: number, method = 'post') {
  assert.equal(response.status, status, path);
  const contract = document.paths[path][method].responses[status];
  assert.ok(contract, `${path} does not declare ${status}`);
  assert.match(response.headers.get('content-type') ?? '', /^application\/json(?:;|$)/i);
  const body: unknown = await response.json();
  const valid = validator.compile(contract.content['application/json'].schema);
  assert.ok(valid(body), path + ' ' + validator.errorsText(valid.errors));
  for (const name of Object.keys(contract.headers ?? {})) {
    assert.ok(validator.validate(contract.headers[name].schema, response.headers.get(name)), name);
  }
  return body;
}

const preview = '/tasks/preview';
const draft = '/projects/{project}/tasks/draft';
const create = '/projects/{project}/tasks';
const note = '/projects/{project}/notes/preview';
const body = { title: '  generated  ' };
const successes = new Set<string>();
api.use({
  onRequest({ request }) {
    return new Request(request, { signal: AbortSignal.timeout(5000) });
  },
  async onResponse({ schemaPath, response, request }) {
    const method = request.method.toLowerCase();
    const statuses = Object.keys(document.paths[schemaPath][method].responses).filter(s => /^2\d\d$/.test(s));
    assert.equal(statuses.length, 1);
    await verify(schemaPath, response.clone(), response.ok ? Number(statuses[0]) : response.status, method);
    if (response.ok) successes.add(`${method} ${schemaPath}`);
  },
});
assert.deepEqual((await api.POST(preview, { body })).data, { title: 'generated' });
assert.deepEqual((await api.POST(draft, { params: project, body })).data, { project: 'alpha', title: 'generated' });
assert.deepEqual((await api.POST(note, { params: project, body: { text: ' note ' } })).data,
  { project: 'alpha', text: ' note ' });
const created = await api.POST(create, { params: project, body });
assert.ok(created.data);
const id: number = created.data.id;
assert.ok(Number.isSafeInteger(id) && id > 0);
assert.deepEqual(created.data, { id, project: 'alpha', title: 'generated' });
const detail = '/projects/{project}/tasks/{id}';
const params = { path: { project: 'alpha', id } };
const original = await api.GET(detail, { params });
assert.deepEqual(original.data, { ...created.data, revision: 1 });
const change = { title: 'Updated', revision: original.data.revision };
const updated = await api.PATCH(detail, { params, body: change });
assert.deepEqual(updated.data, { id, project: 'alpha', title: 'Updated', revision: 2 });
const stale = await api.PATCH(detail, { params, body: change });
assert.equal(stale.response.status, 409);
assert.deepEqual(stale.error, { error: 'revision_conflict' });
assert.deepEqual((await api.GET(detail, { params })).data, updated.data);
for (const query of [{ page: 1 }, { cursor: 'start' }]) {
  const listed = await api.GET(create, { params: { ...project, query } });
  assert.ok(listed.data);
  assert.deepEqual(listed.data.data, [{ id, project: 'alpha', title: 'Updated' }]);
  if ('next_cursor' in listed.data) {
    const next: number | null = listed.data.next_cursor;
    assert.equal(query.cursor, 'start');
    assert.equal(next, null);
  } else {
    const total: number = listed.data.total;
    assert.equal(query.page, 1);
    assert.equal(total, 1);
    assert.equal(listed.data.has_more, false);
  }
}
const invalidPage = await api.GET(create, { params: { ...project, query: { page: 0 } } });
assert.equal(invalidPage.response.status, 422);
assert.deepEqual(invalidPage.error, { error: 'invalid_pagination', field: 'page' });

/** Send deliberately invalid input outside the typed client to exercise the wire contract. */
async function probe(path: string, payload: string, status: number, scope = 'alpha', authorized = true) {
  const response = await fetch(base + path.replace('{project}', scope), {
    method: 'POST', body: payload, signal: AbortSignal.timeout(5000),
    headers: { 'Content-Type': 'application/json', ...(authorized ? { Authorization: 'Bearer ' + token } : {}) },
  });
  return verify(path, response, status);
}

let invalidCases = 0;
for (const path of Object.keys(document.paths)) {
  for (const method of Object.keys(document.paths[path])) {
    assert.ok(successes.has(`${method} ${path}`), `No successful typed call for ${method} ${path}`);
  }
  if (!document.paths[path].post) continue;
  const operation = document.paths[path].post;
  const schema = operation.requestBody.content['application/json'].schema;
  const valid = validator.compile(schema);
  // Compile even the service outage and quota responses that this fixture does not trigger.
  for (const status of Object.keys(operation.responses)) {
    const response = operation.responses[status];
    validator.compile(response.content['application/json'].schema);
    for (const name of Object.keys(response.headers ?? {})) {
      validator.compile(response.headers[name].schema);
    }
  }
  const [field] = schema.required;
  assert.ok(valid({ [field]: 'example' }));
  const cases: Record<string, unknown> = {
    expected_object: [], missing_field: {}, null_field: { [field]: null },
    expected_string: { [field]: 42 }, blank_field: { [field]: ' \u0085 ' },
  };
  const errors = operation.responses[422].content['application/json'].schema.oneOf;
  assert.deepEqual(errors.map((e: { const: { error: string } }) => e.const.error).sort(), Object.keys(cases).sort());
  for (const { const: expected } of errors) {
    const input = cases[expected.error];
    assert.equal(valid(input), false);
    assert.deepEqual(await probe(path, JSON.stringify(input), 422), expected);
    invalidCases++;
  }
  await probe(path, '{', 400);
  assert.equal(Boolean(operation.security?.length), path !== preview);
  if (operation.security?.length) {
    await probe(path, '{', 401, 'alpha', false);
    await probe(path, '{', 403, 'beta');
  }
}
console.log(`Verified ${successes.size} typed operations and ${invalidCases} derived validation cases plus malformed input and access errors`);
