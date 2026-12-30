// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-fill-choice.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — The Fill Choice Stays
 * DESCRIPTION:
 * The source and level chosen to fill a layer stay chosen over a redraw, such
 * as the one after answering « No » to the confirmation.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');

test('« No » to the confirmation keeps the source and level chosen', async () => {
	const page = await boot();
	await page.openTool('fill');
	if (page.$('#le-fill-load')) {
		page.click('#le-fill-load');
		await page.settle();
	}
	const source = page.get('#le-fill-source').options[1].value;
	page.choose('#le-fill-source', source);
	page.choose('#le-fill-level', 'shift');
	page.click('#le-fill-apply');
	page.answer(false);
	assert.equal(page.get('#le-fill-source').value, source);
	assert.equal(page.get('#le-fill-level').value, 'shift');
});
