// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-fix-context-words.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page — A Repeat or Magic Key in Words
 * DESCRIPTION:
 * What a screen reader hears of a repeat key and of a magic key, on the board,
 * in the table of the layout and in a comparison: what the key is. Both were
 * once said « disabled », the word of a key that does nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');
const { applyMapping } = require('../lib/mutation-layout-editor-keys.cjs');

test('a repeat key and a magic key are said for what they are, not disabled', async () => {
	const page = await openSource(layer('base', [], 'KeyA = { text = "a" }'));
	await page.selectKey('KeyA');
	for (const [kind, words] of [
		['repeat', 'Repeat key'],
		['magic', 'Magic key of the layout'],
		['disabled', 'disabled']
	]) {
		applyMapping(page, kind);
		const name = page.get('#le-board [data-code="KeyA"] .keyviz-button').getAttribute('aria-label');
		assert.equal(name.split('. ')[1], `Base ${words}`);
	}
});
