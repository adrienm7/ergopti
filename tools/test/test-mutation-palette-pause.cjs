// tools/test/test-mutation-palette-pause.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Pause Command Tests
 * DESCRIPTION:
 * While the palette shows « pause N », no hotstring is listed, so no key may act
 * on one: a hotstring whose text holds the same words stays unreachable until
 * the command is left.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./support/mutation-palette-page.cjs');

const it = load();
it.open({
	entries: [
		{ id: 'l1', trigger: 'lunch★', output: 'pause 15 minutes', category: 'c', category_label: 'C' }
	]
});
it.type('pause 15');
assert.deepEqual(
	it.rows().map((row) => row.id),
	['result-pause']
);
assert.equal(it.key('ArrowRight'), false, '→ finds no result to open');
assert.equal(it.elements.actions.hidden, true, 'no menu on a hotstring that is not shown');
it.pageKey({ key: '1', code: 'Digit1', ctrlKey: true });
assert.deepEqual(it.sent(), ['ready'], 'a digit inserts nothing that is not shown');
it.key('ArrowDown');
assert.equal(it.elements.results.attributes['aria-activedescendant'], 'result-pause');
it.key('Enter');
assert.equal(it.last().action, 'pause', 'Enter still pauses');

console.log('PASS hotstring palette pause command (no hidden result is acted on)');
