// tools/test/test-lib-lua-manifest-view.cjs

/**
 * ==============================================================================
 * MODULE: Lua Manifest View Test
 * DESCRIPTION:
 * Reads the manifest text of each Lua driver, once, and refuses the drivers that have
 * none.
 *
 * ROOT CAUSE ENCODED:
 * The parity gates parse this text. The other driver's manifest served under this
 * name would compare a driver with itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const GENERATOR = require.resolve('../build/generators/build-features-manifest.js');
const asked = [];
const answer = (platform) => {
	asked.push(platform);
	return { source: `text of ${platform}`, model: {} };
};
require.cache[GENERATOR] = { id: GENERATOR, loaded: true, exports: { luaDriverManifest: answer } };
try {
	const { luaManifestSource } = require('../lib/features/lua-manifest-view.cjs');
	for (const [driver, platform] of [
		['linux', 'linux'],
		['macos', 'hs'],
		['linux', 'linux']
	])
		assert.equal(luaManifestSource(driver), `text of ${platform}`);
	assert.deepEqual(asked, ['linux', 'hs'], 'each driver is rendered once');
	for (const driver of ['windows', 'hs', undefined])
		assert.throws(() => luaManifestSource(driver), new RegExp(`for driver ${driver}$`));
} finally {
	delete require.cache[GENERATOR];
}
console.log('[OK] Lua manifest view: each driver reads its own manifest.');
