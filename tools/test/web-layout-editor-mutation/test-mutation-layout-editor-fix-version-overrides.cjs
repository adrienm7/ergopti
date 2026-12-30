// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-version-overrides.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — One OS's Differences With a Saved Version
 * DESCRIPTION:
 * In « Compare », a row of one OS shows what the key types on that OS. A side
 * without an override for it types the mapping every OS shares, not nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { applyMapping, mapping } = require('../lib/mutation-layout-editor-keys.cjs');

const rows = (page) =>
	page
		.$$('#le-version-diff-table tbody tr')
		.map((row) => [...row.children].map((cell) => cell.textContent));

/** A copy of Ergopti saved as a version, then é typed on KeyA for one OS. */
async function overridden(platform) {
	const page = await boot();
	await page.openTool('versions');
	page.click('#le-version-save');
	await page.settle();
	page.choose('#le-scope', platform);
	await page.selectKey('KeyA');
	applyMapping(page, 'text', { '#le-text': 'é' });
	await page.openTool('versions');
	page.click('#le-version-diff-0');
	return page;
}

for (const platform of ['windows', 'macos', 'linux']) {
	test(`a new ${platform} override compares with the shared mapping`, async () => {
		const page = await overridden(platform);
		const found = rows(page);
		assert.equal(found.length, 2);
		for (const [index, layer] of ['base', 'shift'].entries()) {
			const shared = mapping(page, 'KeyA', layer).text;
			const typed = mapping(page, 'KeyA', layer, platform).text;
			assert.deepEqual(found[index].slice(2), [shared, typed]);
		}
	});

	test(`a ${platform} override since removed compares with the shared mapping`, async () => {
		const page = await overridden(platform);
		page.click('#le-version-save');
		page.click('#le-undo');
		page.click('#le-version-diff-1');
		const found = rows(page);
		assert.equal(found.length, 2);
		assert.deepEqual(found[0].slice(2), ['é', mapping(page, 'KeyA').text]);
	});
}
