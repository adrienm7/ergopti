// tools/test/test-chromium-executable.cjs

/**
 * ==============================================================================
 * MODULE: Chromium Executable Test
 * DESCRIPTION:
 * Which browser a check starts on each kind of host: the named one always wins,
 * a cloud host's shared one replaces a missing Playwright version, and a host
 * with none answers null, which defers the gate instead of failing it.
 *
 * USAGE: node ./tools/test/test-chromium-executable.cjs
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { chromiumExecutable } = require('./lib/chromium-executable.cjs');

const INSTALLED = '/cache/chromium-1/chrome';
const SHARED = path.join('/browsers', 'chromium_headless_shell');
const HOST = '/usr/bin/chromium';
const playwright = { executablePath: () => INSTALLED };
const on = (present, env = {}) =>
	chromiumExecutable(playwright, { env, exists: (file) => present.includes(file) });
const cloud = { PLAYWRIGHT_BROWSERS_PATH: '/browsers' };

assert.equal(on([INSTALLED, HOST], { CHROMIUM_EXECUTABLE: '/mine' }), '/mine');
assert.equal(on([INSTALLED, SHARED, HOST], cloud), INSTALLED);
assert.equal(on([SHARED, HOST], cloud), SHARED, 'another version of the shared browser');
assert.equal(on([SHARED, HOST]), HOST, 'the shared folder counts only when the host names it');
assert.equal(on([HOST], cloud), HOST);
assert.equal(on([], cloud), null);

console.log('[OK] The browser of a check: named, installed, shared, then the host’s own.');
