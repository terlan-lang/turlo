import createClient from 'openapi-fetch';
import type { paths } from './_build/api.js';

/** Bind the exported task API to a trusted server. Supply the raw bearer token for project routes. */
export function tasksClient(baseUrl: string, token?: string) {
  return createClient<paths>({
    baseUrl,
    headers: token ? { Authorization: `Bearer ${token}` } : {},
  });
}
