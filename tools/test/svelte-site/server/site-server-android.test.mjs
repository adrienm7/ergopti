// tools/test/svelte-site/server/site-server-android.test.mjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard Facts Test
 * DESCRIPTION:
 * What several pages say of the Android keyboard: the hundreds of layouts it
 * carries, never one more than the library holds, and its file with its stage.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadSite } from '../support/site-routes-loader.mjs';

let layouts = 0;
const { androidDownload, libraryHundreds } = await loadSite('lib/server/android.server.js', {
	'./analyzer.server.js': { analyzer: { engine: { libraryLayouts: () => Array(layouts) } } },
	'./downloads.server.js': {
		DOWNLOADS: { android: { app: '/app.apk', appFiles: ['app.apk'], optional: true } },
		stageWord: (system, language) => `${system} stage ${language}`
	}
});

test('the size of the library is its hundreds, read at each call', () => {
	for (const [count, said] of [
		[899, 800],
		[900, 900]
	]) {
		layouts = count;
		assert.equal(libraryHundreds(), said);
	}
});

test('the file carries its stage, which the page also says', () => {
	assert.deepEqual(androidDownload('fr'), {
		file: {
			id: 'android',
			href: '/app.apk',
			files: ['app.apk'],
			optional: true,
			stage: 'android stage fr'
		},
		status: 'android stage fr'
	});
});
