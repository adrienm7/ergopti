// tools/test/svelte-site/fixes/version-prefix-boundary.test.mjs

/**
 * ==============================================================================
 * MODULE: Version Prefix Boundary
 * DESCRIPTION:
 * A version prefix names whole parts: « 2.1 » is not a prefix of 2.10.x.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { load, run, test } from '../support/site-lib-loader.mjs';

const versions = await load('js/getVersions.js');

test('a prefix stops at a part of the version', () => {
	const files = ['v2.1.0', 'v2.1.4', 'v2.10.0', 'v21.0.0'];
	globalThis.__siteGlob = () => Object.fromEntries(files.map((file) => [`/x/${file}.json`, null]));
	const list = (prefix) => versions.getFilteredFileVersions('kla_iso', prefix);
	assert.deepEqual(list('2.1'), ['2.1.0', '2.1.4']);
	assert.deepEqual(list('2'), ['2.1.0', '2.1.4', '2.10.0']);
	assert.deepEqual(list('2.1.4'), ['2.1.4']);
	assert.equal(versions.getLatestVersion('kla_iso', '2.1'), '2.1.4');
});

await run('version-prefix-boundary');
