// tools/test/analyzer-formats/corpus_files.own_layouts.test.cjs

/**
 * ==============================================================================
 * MODULE: The User's Own Layouts
 * DESCRIPTION:
 * ownLayouts() gives the layouts the user keeps: the app's store when the host
 * offers one, else the ones this browser's Comparer settings hold.
 *
 * FEATURES & RATIONALE:
 * 1. Unreadable or damaged browser storage holds no layout, as the Comparer
 *    reads it; a store that fails is said, never taken for an empty one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

/** The corpus script on a page whose storage holds `stored`, reading `keys`. */
function files({ host, stored, refuses }) {
	const read = [];
	const localStorage = {
		getItem(key) {
			read.push(key);
			if (refuses) throw new Error('storage refused');
			return stored === undefined ? null : stored;
		}
	};
	const window = { localStorage, LAYOUT_ANALYSIS_HOST: host };
	return { api: load('corpus_files.js', 'LAYOUT_ANALYSIS_FILES', { window }), read };
}

/** Without a store, the browser's saved settings answer. */
async function fromBrowser() {
	const kept = [{ name: 'Mine' }];
	const page = files({ stored: JSON.stringify({ imported: kept }) });
	assert.deepStrictEqual(await page.api.ownLayouts(), kept);
	assert.deepStrictEqual(page.read, [page.api.SETTINGS_KEY]);
	// A host without a store of its own leaves the browser's.
	const inlined = files({ host: {}, stored: JSON.stringify({ imported: kept }) });
	assert.deepStrictEqual(await inlined.api.ownLayouts(), kept);

	for (const stored of [undefined, '', 'null', '5', '{}', '{"imported":"all"}', '{damaged'])
		assert.deepStrictEqual(await files({ stored }).api.ownLayouts(), [], String(stored));
	assert.deepStrictEqual(await files({ refuses: true }).api.ownLayouts(), []);
}

/** A host's store answers alone, its failure included. */
async function fromHost() {
	const stored = [{ name: 'On disk' }];
	const host = { store: { list: async () => stored } };
	const page = files({ host, stored: JSON.stringify({ imported: [{ name: 'Browser' }] }) });
	assert.deepStrictEqual(await page.api.ownLayouts(), stored);
	assert.deepStrictEqual(page.read, [], 'the browser storage is not read');

	const broken = { store: { list: () => Promise.reject(new Error('disk unreadable')) } };
	await assert.rejects(files({ host: broken }).api.ownLayouts(), { message: 'disk unreadable' });
}

module.exports = async () => {
	await fromBrowser();
	await fromHost();
};
