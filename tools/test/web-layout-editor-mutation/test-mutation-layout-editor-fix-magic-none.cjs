// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-magic-none.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — A Magic Key on a Layout Without a Table
 * DESCRIPTION:
 * Choosing « Magic key » on a layout that has no magic table yet: the panel
 * holds its fields alone. It once wrote the word « null » under them, where the
 * list of tables goes when the layout has some.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

test('choosing a magic key where the layout has no table writes no stray word', async () => {
	const page = await openSource(layer('base', [], 'KeyA = { text = "a" }'));
	await page.selectKey('KeyA');
	page.choose('#le-kind', 'magic');
	const panel = page.get('.le-mapping-fields');
	const loose = panel.childNodes.filter((node) => node.nodeType !== 1);
	assert.deepEqual(
		loose.map((node) => node.textContent),
		[]
	);
	assert.equal(page.$('#le-magic-tables-list'), null);
	page.click('#le-magic-table-add');
	page.choose('#le-kind', 'magic');
	assert.ok(page.$('#le-magic-tables-list'));
});
