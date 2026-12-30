// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-add-layer.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — A Refused Layer Changes Nothing Shown
 * DESCRIPTION:
 * « Add a layer » with the id of an existing layer is refused: the message says
 * so, and the layer shown stays.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');

const selected = (page) =>
	page.get('#le-layerbar [aria-selected="true"]').getAttribute('data-layer');

test('a refused « Add a layer » keeps the layer shown', async () => {
	const page = await boot();
	await page.openTool('layers');
	const before = selected(page);
	assert.equal(before, 'base');
	page.type('#le-layer-id', 'shift');
	page.click('#le-layer-add');
	assert.equal(page.message().kind, 'error');
	assert.equal(selected(page), before);
});
