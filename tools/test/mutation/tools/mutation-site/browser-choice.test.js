// tools/test/mutation/tools/mutation-site/browser-choice.test.js

/**
 * ==============================================================================
 * MODULE: Which Browser The Pages Open In
 * DESCRIPTION:
 * The one the test names comes first, then the one Playwright installed, then those
 * of the machine; a machine without any says how to get one.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import path from 'node:path';
import test from 'node:test';

const BROWSER = new URL('../../../../mutation/modules/svelte-site/browser.mjs', import.meta.url)
	.href;
const OWN = '/usr/bin/google-chrome';

/** What a process starts, where only some files are browsers. */
function started(there, variables = {}) {
	const script = `import fs from 'node:fs';
import { chromium } from 'playwright';
const there = ${JSON.stringify(there)};
const { existsSync } = fs;
fs.existsSync = (file) =>
	/chrom/.test(file) ? there.includes(file === '/playwright/chromium' ? 'installed' : file) : existsSync(file);
chromium.executablePath = () => '/playwright/chromium';
chromium.launch = async (options) => {
	console.log(JSON.stringify(options));
	throw new Error('not started here');
};
const { openPage } = await import(${JSON.stringify(BROWSER)});
await openPage({ stubs: new Map(), base: '', env: {}, page: { url: '/' } }, {}).catch((error) =>
	console.log(JSON.stringify([error.constructor.name, error.message, error.cause?.message])));`;
	const env = { ...process.env, ...variables };
	for (const name of ['CHROMIUM_EXECUTABLE', 'PLAYWRIGHT_BROWSERS_PATH'])
		if (!(name in variables)) delete env[name];
	const { stdout, stderr } = spawnSync(process.execPath, ['--input-type=module', '-e', script], {
		cwd: import.meta.dirname,
		env,
		encoding: 'utf8'
	});
	assert.equal(stderr, '');
	return stdout
		.trim()
		.split('\n')
		.map((line) => JSON.parse(line));
}
const failure = ['InfrastructureError', 'Chromium did not start', 'not started here'];
const SHARED = path.join('/shared', 'chromium_headless_shell');

test('the browser the test names is started, there or not', () => {
	const named = { CHROMIUM_EXECUTABLE: '/named', PLAYWRIGHT_BROWSERS_PATH: '/shared' };
	assert.deepEqual(started(['installed', SHARED, OWN], named), [
		{ executablePath: '/named' },
		failure
	]);
});

test('the one of Playwright is started first, then one it shares, then the machine’s', () => {
	const shared = { PLAYWRIGHT_BROWSERS_PATH: '/shared' };
	assert.deepEqual(started(['installed', SHARED, OWN], shared), [
		{ executablePath: '/playwright/chromium' },
		failure
	]);
	assert.deepEqual(started([SHARED, OWN], shared), [{ executablePath: SHARED }, failure]);
	assert.deepEqual(started([OWN, '/usr/bin/chromium'], shared)[0], { executablePath: OWN });
	assert.deepEqual(started(['/usr/bin/chromium'], shared)[0], {
		executablePath: '/usr/bin/chromium'
	});
	assert.deepEqual(started(['chromium_headless_shell', OWN])[0], { executablePath: OWN });
});

test('a page is English, at the hour of Greenwich, and waits five seconds', () => {
	const script = `import { chromium } from 'playwright';
const said = {};
chromium.launch = async () => ({
	newContext: async (options) => ({
		setDefaultTimeout: (ms) => console.log(JSON.stringify([options, ms])),
		route: () => process.exit()
	})
});
const { openPage } = await import(${JSON.stringify(BROWSER)});
await openPage({ stubs: new Map(), base: '', env: {}, page: { url: '/' } }, {});`;
	const { stdout } = spawnSync(process.execPath, ['--input-type=module', '-e', script], {
		cwd: import.meta.dirname,
		env: { ...process.env, CHROMIUM_EXECUTABLE: '/named' },
		encoding: 'utf8'
	});
	assert.deepEqual(JSON.parse(stdout), [{ locale: 'en-US', timezoneId: 'UTC' }, 5000]);
});

test('a machine without a browser says how to have one', () => {
	assert.deepEqual(started([]), [
		[
			'InfrastructureError',
			'No Chromium: run `npx playwright install chromium` or set CHROMIUM_EXECUTABLE',
			null
		]
	]);
});
