// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-redo-layer.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — The Layer Shown After Redo
 * DESCRIPTION:
 * Undo back to a kept import, which has no layer, then Redo: the layout opened
 * over it shows its base layer again. It once showed none: no layer was chosen
 * and the panel of a key had no mapping to edit.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { blankPage, exported } = require('../lib/mutation-layout-editor-open-save.cjs');

test('a layout brought back by Redo shows its base layer', async () => {
	const file = await exported(await boot(), 'macos_iso');
	const page = await blankPage();
	const source = page.source();
	await page.openFile('k.keylayout', file.bytes);
	assert.equal(page.$('#le-layerbar [data-layer].active'), null);
	await page.openFile('b.toml', source);
	page.click('#le-undo');
	assert.equal(page.$('#le-layerbar [data-layer].active'), null);
	page.click('#le-redo');
	assert.equal(page.get('[data-layer="base"]').getAttribute('aria-selected'), 'true');
	await page.selectKey('KeyA');
	assert.ok(page.$('#le-kind'));
});
