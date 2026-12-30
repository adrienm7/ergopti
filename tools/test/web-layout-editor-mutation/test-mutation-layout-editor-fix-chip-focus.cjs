// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-chip-focus.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — The Focus on a Key Drawn Twice
 * DESCRIPTION:
 * The up and down arrows are drawn small on the board, where they cannot be
 * focused, and are chosen by a button under it. Choosing one redraws the page:
 * the focus stays on that button. It once went to the drawing, which cannot
 * hold it, and a keyboard user started again from the top of the page.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

test('choosing an arrow under the board keeps the focus on its button', async () => {
	const page = await openSource(layer('base', [], 'KeyA = { text = "a" }'));
	for (const code of ['ArrowUp', 'ArrowDown', 'AudioVolumeMute']) {
		const chip = `.le-media button[data-code="${code}"]`;
		page.click(chip);
		assert.equal(page.active.localName, 'button', code);
		assert.equal(page.active, page.get(chip), code);
	}
});
