/** Prefer the configured or bundled browser. Allow an installed Playwright Chromium on Linux. */
import { existsSync, readdirSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { createRequire } from 'node:module';

const { chromium } = createRequire(import.meta.url)('playwright');

export function launchBrowser() {
  const cache = process.env.PLAYWRIGHT_BROWSERS_PATH || join(homedir(), '.cache/ms-playwright');
  if (process.env.CHROMIUM || existsSync(chromium.executablePath()) || process.platform !== 'linux' || !existsSync(cache)) {
    return chromium.launch({ executablePath: process.env.CHROMIUM });
  }
  const binary = readdirSync(cache).filter(name => /^chromium_headless_shell-\d+$/.test(name))
    .sort((a, b) => b.localeCompare(a, 'en', { numeric: true }))
    .map(name => join(cache, name, 'chrome-headless-shell-linux64', 'chrome-headless-shell')).find(path => existsSync(path));
  if (binary) console.log('Using installed Chromium', binary);
  return chromium.launch({ executablePath: binary });
}
