// tools/test/test-mutation-palette-keys.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Keyboard Tests
 * DESCRIPTION:
 * Presses the keys of the shipped hotstring palette: which row each arrow,
 * page and edge key reaches, which keys the field keeps for its caret, how the
 * past searches are walked, what Tab does with the pills, what Enter and Space
 * insert, and that an input method keeps its own keys.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load, STRINGS } = require('./support/mutation-palette-page.cjs');

/** A page already answered by its host. */
function opened(extra, options) {
	const it = load(options);
	it.open(extra);
	return it;
}
const MANY = Array.from({ length: 5 }, (_, at) => ({
	id: 'm' + at,
	trigger: 'm' + at,
	output: 'row ' + at,
	category: 'c',
	category_label: 'C'
}));

// ===============================
// ===== 1) The first screen =====
// ===============================

{
	const it = opened();
	assert.equal(it.active(), 0, 'the first row is the active one');
	assert.equal(
		it.elements.search.attributes['aria-activedescendant'],
		undefined,
		'the field is read as itself until the arrows move'
	);
	assert.equal(it.elements.results.attributes['aria-activedescendant'], 'result-0');
	it.key('ArrowDown');
	assert.equal(it.elements.search.attributes['aria-activedescendant'], 'result-1');
	it.fire(it.elements.search, 'focus');
	assert.equal(it.elements.search.attributes['aria-activedescendant'], undefined);
	it.type('a');
	assert.equal(it.elements.search.attributes['aria-activedescendant'], 'result-0', 'and typing');
}

// ================================
// ===== 2) Moving among rows =====
// ================================

{
	const it = opened({ entries: MANY, history: [] });
	assert.equal(it.key('ArrowDown'), true, 'the arrow never moves the caret');
	assert.equal(it.active(), 1, 'one row at a time');
	assert.equal(it.key('ArrowUp'), true);
	assert.equal(it.active(), 0);
	assert.equal(it.key('PageDown'), true, 'the page never scrolls');
	assert.equal(it.active(), 4);
	assert.equal(it.key('PageUp'), true);
	assert.equal(it.active(), 0);
	assert.equal(it.key('End'), false, 'End stays the caret’s in the field');
	assert.equal(it.active(), 0);
	assert.equal(it.listKey('End'), true);
	assert.equal(it.active(), 4);
	assert.equal(it.key('Home'), false, 'and so does Home');
	assert.equal(it.active(), 4);
	assert.equal(it.listKey('Home'), true);
	assert.equal(it.active(), 0);
	assert.equal(it.key('a'), false, 'a letter is the field’s');
}

// ================================
// ===== 3) Choosing a result =====
// ================================

{
	const it = opened({ entries: MANY });
	assert.equal(it.key(' '), false, 'a space is typed in the field');
	assert.deepEqual(it.sent(), ['ready']);
	it.key('ArrowDown');
	assert.equal(it.key('Enter'), true);
	assert.equal(it.last().id, 'm1');
	const list = opened({ entries: MANY });
	assert.equal(list.listKey(' '), true, 'a space chooses on the list');
	assert.equal(list.last().id, 'm0');
}
{
	const it = opened();
	assert.equal(it.key('Enter', { isComposing: true }), false, 'an input method keeps Enter');
	assert.equal(it.key('Enter', { keyCode: 229 }), false);
	assert.deepEqual(it.sent(), ['ready']);
}

// ================================
// ===== 4) The past searches =====
// ================================

{
	const it = opened({ entries: MANY });
	it.key('ArrowUp');
	assert.equal(it.elements.search.value, 'sig', 'the most recent search first');
	it.key('ArrowUp');
	it.key('ArrowUp');
	assert.equal(it.elements.search.value, 'cv', 'the oldest one stays');
	it.key('ArrowDown');
	assert.equal(it.elements.search.value, 'sig');
	it.key('ArrowDown');
	assert.equal(it.elements.search.value, '');
}
{
	const it = opened({ entries: MANY, history: ['m', 'row'] });
	it.key('ArrowDown');
	it.key('ArrowDown');
	assert.equal(it.active(), 2);
	it.type('');
	it.key('ArrowDown');
	it.key('ArrowDown');
	it.type('');
	it.key('ArrowUp');
	assert.equal(it.elements.search.value, 'm');
	assert.equal(it.rows().length, 5, 'its results are drawn');
	assert.equal(it.active(), 0, 'from the first');
}
{
	const it = opened({ history: ['cv', 'eme'] });
	it.key('ArrowUp');
	assert.deepEqual(it.triggers(), ['cv★'], 'a recalled search filters the rows');
	it.pageKey({ key: 'Escape' });
	it.key('ArrowUp');
	assert.equal(it.elements.search.value, 'cv', 'a cleared field recalls from the latest again');
}
{
	const it = opened();
	it.type('e');
	it.key('ArrowUp');
	assert.equal(it.elements.search.value, 'e', 'a typed search is not replaced');
}

// ==================================
// ===== 5) Tab and the pills =====
// ==================================

{
	const early = load();
	assert.equal(early.key('Tab'), false, 'before the host answers, Tab only leaves the field');
	const it = opened();
	assert.equal(it.key('Tab'), false, 'no pill: the focus moves on');
	assert.equal(it.elements.search.value, '');
	it.type('#');
	assert.equal(it.listKey('Tab'), false, 'from the list too');
	assert.equal(it.key('Tab', { shiftKey: true }), false, 'Shift+Tab goes back');
	assert.equal(it.elements.search.value, '#');
	assert.equal(it.key('Tab'), true, 'the focus stays in the field');
	assert.equal(it.elements.search.value, '#magickey ');
}

// ===================================
// ===== 6) The pause command =====
// ===================================

{
	const strings = { ...STRINGS, 'hotstring_palette.pause_word': 'suspendre' };
	for (const query of ['pause 5', 'suspendre 5']) {
		const it = opened({}, { strings });
		it.type(query);
		assert.equal(it.rows()[0].id, 'result-pause', `${query} is the command`);
		it.key('Enter');
		assert.equal(it.last().minutes, 5);
	}
}

console.log('PASS hotstring palette keyboard (rows, edges, history, Tab, Enter, pause)');
