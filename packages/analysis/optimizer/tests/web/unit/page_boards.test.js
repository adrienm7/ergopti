// packages/analysis/optimizer/tests/web/unit/page_boards.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Boards Tests
 * DESCRIPTION:
 * Holds the board of the start layout to what a reader meets on it: which keys
 * are drawn on each keyboard and what each one shows and is called (its
 * character, then its place in words), on layouts that lack what the usual ones
 * have. The boards are the real keyviz drawings.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, openPage, said } = require('../support/optimizer_page.js');

const SAVED = 'ergopti.layout_optimizer.v1';
// Layouts with what the usual ones lack: a dead key without an accent
// (engram_es), a on Caps Lock and q on Tab (typematrix), t on a thumb key
// (hands_down_gold), keys without a row (antibracket).
const LAYOUTS = ['azerty', 'qwerty', 'engram_es', 'typematrix', 'hands_down_gold', 'antibracket'];

const keysOf = (page, board) => page.$(board).querySelectorAll('[data-key-id]');
const keyOf = (page, board, code) => {
	const key = keysOf(page, board).find((node) => node.getAttribute('data-key-id') === code);
	if (!key) throw new Error(`${board} draws no ${code}`);
	return key;
};
const buttonOf = (key) => key.querySelector('.keyviz-button');
const nameOf = (key) => buttonOf(key).getAttribute('aria-label');
const press = (page, board, code) => buttonOf(keyOf(page, board, code)).click();
/** The codes a board shows as pressed, to the eye and to a screen reader alike. */
const pressedOn = (page, board) => {
	const spoken = keysOf(page, board).filter(
		(key) => buttonOf(key).getAttribute('aria-pressed') === 'true'
	);
	const seen = keysOf(page, board).filter((key) => key.classList.contains('keyviz-pressed'));
	assert.deepEqual(seen, spoken);
	return seen.map((key) => key.getAttribute('data-key-id')).sort();
};
const place = (row, column) => said('layout_analysis.heat.position', { row, column });
/** The names of a board written as its rows of characters, '' for a key without one. */
const named = (rows) =>
	rows.flatMap((row, r) =>
		row.map((char, c) => (char ? `${char}, ${place(r + 1, c + 1)}` : place(r + 1, c + 1)))
	);
/** A start layout on a keyboard, no key fixed; what is already chosen is not picked again. */
const choose = (page, start, keyboard) => {
	if (page.$('lo-keyboard').value !== keyboard) change(page.$('lo-keyboard'), keyboard);
	// Picking a start frees the fixed keys.
	if (page.$('lo-start').value !== start || page.local.json(SAVED).pinnedCodes.length)
		change(page.$('lo-start'), start);
};

const page = openPage({ library: LAYOUTS });

test('each key is named by its character and its place, row by row', () => {
	choose(page, 'azerty', 'iso');
	assert.deepEqual(
		keysOf(page, 'lo-pin-board').map(nameOf),
		named([
			[...'²&é"\'(-è_çà)='],
			[...'azertyuiop^$'],
			[...'qsdfghjklmù*'],
			[...'<wxcvbn,;:!'],
			['␣']
		])
	);
	assert.equal(
		page.$('lo-pin-board').querySelector('svg').getAttribute('aria-label'),
		said('keyviz.keyboard', { name: 'AZERTY (FR)' })
	);
});

test('a key shows the one character it types without a modifier, in its middle', () => {
	choose(page, 'azerty', 'iso');
	for (const key of keysOf(page, 'lo-pin-board')) {
		const [legend, ...others] = key.querySelectorAll('text');
		assert.deepEqual(others, []);
		const width = Number(key.querySelector('.keyviz-cap').getAttribute('width'));
		assert.equal(Number(legend.getAttribute('x')), width / 2, key.textContent);
	}
});

test('the board grows with its keyboard, 51 px a key at most', () => {
	choose(page, 'azerty', 'iso');
	// The home row ends 13.75 keys from the left edge.
	assert.equal(page.$('lo-pin-board').style.maxWidth, '701.25px');
	choose(page, 'azerty', 'ansi');
	// Backslash ends the row above it, 14.75 keys from the left edge.
	assert.equal(page.$('lo-pin-board').style.maxWidth, '752.25px');
	assert.equal(nameOf(keyOf(page, 'lo-pin-board', 'Backslash')), `*, ${place(2, 13)}`);
});

test('a dead key shows and says its bare accent', () => {
	choose(page, 'azerty', 'iso');
	const key = keyOf(page, 'lo-pin-board', 'BracketLeft');
	assert.equal(nameOf(key), `^, ${place(2, 11)}`);
	assert.equal(key.textContent, '^');
	assert.ok(key.classList.contains('keyviz-dead'));
	const azerty = page.E.libraryLayouts().find((layout) => layout.id === 'azerty');
	assert.equal(key.getAttribute('data-dead-state'), azerty.rows.BracketLeft[0].dead);
});

test('a dead key that types no accent alone is named by a star', () => {
	choose(page, 'engram_es', 'iso');
	const key = keyOf(page, 'lo-pin-board', 'KeyH');
	assert.equal(nameOf(key), `★, ${place(3, 6)}`);
	assert.equal(key.textContent, '◌');
});

test('a layout that types on Caps Lock and Tab has those keys at their place', () => {
	choose(page, 'typematrix', 'iso');
	assert.equal(nameOf(keyOf(page, 'lo-pin-board', 'CapsLock')), `a, ${place(3, 1)}`);
	assert.equal(nameOf(keyOf(page, 'lo-pin-board', 'Tab')), `q, ${place(2, 1)}`);
	assert.equal(nameOf(keyOf(page, 'lo-pin-board', 'KeyA')), `s, ${place(3, 2)}`);
});

test('two keys of a layout on one place of a keyboard are drawn as one', () => {
	choose(page, 'typematrix', 'ortho');
	const drawn = keysOf(page, 'lo-pin-board').map((key) => key.getAttribute('data-key-id'));
	assert.ok(!drawn.includes('CapsLock'));
	assert.equal(drawn.length, new Set(drawn).size);
	assert.equal(keyOf(page, 'lo-pin-board', 'KeyQ').textContent, 'w');
});

test('a thumb key shows the letter it types', () => {
	choose(page, 'hands_down_gold', 'corne');
	const key = keyOf(page, 'lo-pin-board', 'NonConvert');
	assert.equal(key.textContent, 't');
	assert.match(nameOf(key), /^t, /);
	assert.ok(key.classList.contains('keyviz-finger-thumb'));
});

test('a key drawn higher never says a later row, on a keyboard of staggered columns', () => {
	choose(page, 'azerty', 'corne');
	const drawn = keysOf(page, 'lo-pin-board').map((key) => ({
		top: Number(/translate\(\S+ (\S+)\)/.exec(key.getAttribute('transform'))[1]),
		row: Number(/\|row=(\d+)/.exec(nameOf(key))[1])
	}));
	drawn.sort((a, b) => a.top - b.top || a.row - b.row);
	assert.equal(drawn[0].row, 1);
	assert.deepEqual(
		drawn.map((key) => key.row),
		drawn.map((key) => key.row).sort((a, b) => a - b)
	);
	assert.ok(drawn.at(-1).row > 1);
});

test('a key the layout has no row for is blank and named by its place alone', () => {
	choose(page, 'antibracket', 'iso');
	const key = keyOf(page, 'lo-pin-board', 'Quote');
	assert.equal(nameOf(key), place(3, 11));
	assert.equal(key.textContent, '');
	assert.ok(key.classList.contains('keyviz-blank'));
	press(page, 'lo-pin-board', 'Quote');
	assert.deepEqual(pressedOn(page, 'lo-pin-board'), ['Quote']);
});
