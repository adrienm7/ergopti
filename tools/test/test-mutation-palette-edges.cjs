// tools/test/test-mutation-palette-edges.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Edge Tests
 * DESCRIPTION:
 * What stays in place in the palette and its choice list: the active row before
 * the catalogue arrives and after a language change, the list after a key that
 * moves nothing, and the host's order with another sort engine.
 *
 * FEATURES & RATIONALE:
 * 1. Each page sorts with its own engine: the order is also checked with one
 *    that reads « greater than zero », as a WebView may.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { load, ENTRIES, STRINGS } = require('./support/mutation-palette-page.cjs');

/** A stable insertion sort that moves an element only past a greater one. */
const GREATER_THAN_SORT = `
	Array.prototype.sort = function (compare) {
		for (let index = 1; index < this.length; index++) {
			const value = this[index];
			let at = index;
			for (; at > 0 && compare(this[at - 1], value) > 0; at--) this[at] = this[at - 1];
			this[at] = value;
		}
		return this;
	};
`;

/** A page turned into a choice list of three results. */
function choosing() {
	const it = load();
	it.receive({
		session: 'choice-1',
		mode: 'choose',
		entries: ['Hello', 'Hi', 'Hey'].map((output, at) => ({ id: 'r' + (at + 1), output })),
		keys: {}
	});
	return it;
}

// =====================================
// ===== 1) The choice list ============
// =====================================

{
	const it = choosing();
	assert.deepEqual(
		it.rows().map((row) => row.tag),
		['li', 'li', 'li'],
		'each result is a list item'
	);
	assert.equal(it.elements.results.textContent, 'Hello1Hi2Hey3', 'the list holds its rows only');
}
{
	const it = choosing();
	it.pageKey({ key: 'PageDown' });
	it.pageKey({ key: 'PageUp' });
	it.pageKey({ key: 'Enter' });
	assert.equal(it.last().id, 'r1', 'Page Up goes back to the first result');
}
{
	// A digit naming no row leaves the list where the pointer scrolled it.
	const it = choosing();
	it.scrolled.length = 0;
	it.pageKey({ key: '9', code: 'Digit9' });
	assert.deepEqual(it.scrolled, []);
}

// =====================================
// ===== 2) The palette ================
// =====================================

{
	const it = load();
	it.open();
	assert.equal(it.active(), 0, 'the first result is the active one');
	assert.deepEqual(
		it.rows().map((row) => row.tag),
		['li', 'li', 'li']
	);
}
{
	// An arrow pressed while the catalogue is still on its way moves nothing.
	const it = load();
	it.key('ArrowDown');
	it.open({ history: [] });
	assert.equal(it.active(), 0);
}
{
	// A pause typed in the language of the menu, clicked, then refused: once the
	// language changes, the words are a search again, from its first result.
	const strings = { ...STRINGS, 'hotstring_palette.pause_word': 'attends' };
	const entries = [{ ...ENTRIES[0], output: 'attends 5 minutes' }];
	const it = load({ strings });
	it.open({ entries });
	it.type('attends 5');
	it.fireDocument('click', { target: it.rows()[0] });
	assert.equal(it.last().action, 'pause');
	it.open({ entries });
	it.strings['hotstring_palette.pause_word'] = 'pause';
	it.fireDocument('i18n:applied');
	assert.equal(it.rows().length, 1);
	assert.equal(it.active(), 0);
}
{
	const it = load();
	vm.runInContext(GREATER_THAN_SORT, it.sandbox);
	it.open();
	assert.deepEqual(it.triggers(), [',sig', 'cv★', 'eme★'], 'own first, then the host order');
}

console.log('PASS hotstring palette edges (active row, choice list, sort engines)');
