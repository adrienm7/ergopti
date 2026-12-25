// tools/test/svelte-site/fixes/driver-window-strings-retry.test.mjs

/**
 * ==============================================================================
 * MODULE: Driver Window Strings Retry
 * DESCRIPTION:
 * A failed fetch of a locale's strings must not stay cached: the next window
 * fetches them again.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { load, run, test } from '../support/site-lib-loader.mjs';

const host = await load('js/driverWindowHost.js');

test('a failed locale fetch is tried again by the next window', async () => {
	const answers = [
		() => Promise.reject(new Error('offline')),
		async () => ({ ok: false, status: 503 }),
		async () => ({ ok: true, json: async () => ({ hello: 'bonjour' }) })
	];
	globalThis.fetch = () => answers.shift()();
	const received = [];
	const open = () =>
		host.hostDriverWindow({ i18n_apply: (strings) => received.push(strings) }, 'hotstring_editor', {
			asset: (file) => file
		});
	await assert.rejects(open(), { message: 'offline' });
	await assert.rejects(open(), { message: 'Locale fr unavailable: HTTP 503' });
	await open();
	await open();
	assert.deepEqual(received, [{ hello: 'bonjour' }, { hello: 'bonjour' }]);
});

await run('driver-window-strings-retry');
