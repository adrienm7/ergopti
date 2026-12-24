// packages/analysis/optimizer/tests/web/unit/page_boards_choices.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Board Choices Tests
 * DESCRIPTION:
 * Holds a click on a board of the Optimiser page to what it keeps: the keys of
 * the start fixed in place, the letters of the QWERTY board, each shown as
 * pressed; and the two boards of the result, which only outline what changed.
 * The boards are the real keyviz drawings.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, openPage, plain, said } = require('../support/optimizer_page.js');

const SAVED = 'ergopti.layout_optimizer.v1';
const LAYOUTS = ['azerty', 'qwerty'];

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
const outlinedOn = (page, board) =>
	keysOf(page, board)
		.filter((key) => key.classList.contains('lo-changed'))
		.map((key) => key.getAttribute('data-key-id'))
		.sort();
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

// ==================================
// ======= 1/ The fixed keys ========
// ==================================

test('a click fixes a key, a second one frees it, and the choice is kept', () => {
	choose(page, 'azerty', 'iso');
	assert.deepEqual(pressedOn(page, 'lo-pin-board'), []);
	press(page, 'lo-pin-board', 'KeyQ');
	press(page, 'lo-pin-board', 'KeyE');
	assert.deepEqual(pressedOn(page, 'lo-pin-board'), ['KeyE', 'KeyQ']);
	assert.deepEqual(page.local.json(SAVED).pinnedCodes, ['KeyQ', 'KeyE']);
	press(page, 'lo-pin-board', 'KeyQ');
	assert.deepEqual(pressedOn(page, 'lo-pin-board'), ['KeyE']);
	assert.deepEqual(page.local.json(SAVED).pinnedCodes, ['KeyE']);
	assert.deepEqual(outlinedOn(page, 'lo-pin-board'), []);
});

test('the space bar is never fixed', () => {
	choose(page, 'azerty', 'iso');
	press(page, 'lo-pin-board', 'Space');
	assert.deepEqual(pressedOn(page, 'lo-pin-board'), []);
	assert.deepEqual(page.local.json(SAVED).pinnedCodes, []);
});

test('a click on a dead key fixes it without entering it', () => {
	choose(page, 'azerty', 'iso');
	press(page, 'lo-pin-board', 'BracketLeft');
	assert.deepEqual(page.local.json(SAVED).pinnedCodes, ['BracketLeft']);
	assert.equal(keyOf(page, 'lo-pin-board', 'KeyE').textContent, 'e');
});

test('without its default start layout the page opens with no board to fix keys on', () => {
	const bare = openPage({ library: ['qwerty'] });
	assert.equal(bare.$('lo-start').value, '');
	assert.equal(bare.$('lo-pin-board').children.length, 0);
	bare.$('lo-tab-zones').click();
	assert.equal(bare.$('lo-zone-board').children.length, 0);
	change(bare.$('lo-start'), 'qwerty');
	bare.$('lo-tab-pins').click();
	assert.equal(keyOf(bare, 'lo-pin-board', 'KeyQ').textContent, 'q');
});

// ==================================
// ======= 2/ The QWERTY board ======
// ==================================

test('the QWERTY board names its letters only and keeps the ones clicked', () => {
	choose(page, 'azerty', 'iso');
	page.$('lo-tab-shortcuts').click();
	const blank = (count) => Array(count).fill('');
	assert.deepEqual(
		keysOf(page, 'lo-qwerty-board').map(nameOf),
		named([
			blank(13),
			[...'qwertyuiop', '', ''],
			[...'asdfghjkl', '', '', ''],
			['', ...'zxcvbnm', '', '', ''],
			['']
		])
	);
	press(page, 'lo-qwerty-board', 'KeyZ');
	press(page, 'lo-qwerty-board', 'KeyA');
	assert.deepEqual(pressedOn(page, 'lo-qwerty-board'), ['KeyA', 'KeyZ']);
	assert.deepEqual(page.local.json(SAVED).qwertyPins, ['z', 'a']);
	press(page, 'lo-qwerty-board', 'KeyZ');
	assert.deepEqual(pressedOn(page, 'lo-qwerty-board'), ['KeyA']);
	assert.deepEqual(page.local.json(SAVED).qwertyPins, ['a']);
	// A digit is no letter to hold.
	press(page, 'lo-qwerty-board', 'Digit1');
	assert.deepEqual(pressedOn(page, 'lo-qwerty-board'), ['KeyA']);
	assert.deepEqual(page.local.json(SAVED).qwertyPins, ['a']);
	// The Yen key of a Japanese keyboard, which QWERTY does not type on.
	change(page.$('lo-keyboard'), 'jis');
	assert.equal(nameOf(keyOf(page, 'lo-qwerty-board', 'IntlYen')), place(1, 14));
	press(page, 'lo-qwerty-board', 'IntlYen');
	assert.deepEqual(page.local.json(SAVED).qwertyPins, ['a']);
	page.$('lo-tab-pins').click();
});

// ==================================
// ======= 3/ The result ============
// ==================================

test('the result outlines what changed on both boards, whose keys are not buttons', async () => {
	const run = openPage({ library: ['azerty', 'antibracket', 'qwerty'], workers: true, threads: 2 });
	change(run.$('lo-start'), 'antibracket');
	run.$('lo-run').click();
	await run.clock.advance(1);
	const start = run.workers[0].sent[0].request.start;
	const layout = plain(start);
	[layout.rows.KeyA, layout.rows.KeyS] = [layout.rows.KeyS, layout.rows.KeyA];
	// The start has no row for this key; a row that types nothing changes nothing.
	assert.equal(start.rows.Quote, undefined);
	layout.rows.Quote = [null, null, null, null];
	run.workers[0].onmessage({
		data: {
			type: 'progress',
			progress: { best: 1, bestEngine: 1, restart: 0, iteration: 1, evaluations: 1 },
			layout,
			change: { share: 0, count: 0, units: [] }
		}
	});
	await run.clock.advance(1000);
	for (const board of ['lo-start-board', 'lo-result-board']) {
		assert.deepEqual(outlinedOn(run, board), ['KeyA', 'KeyS'], board);
		assert.deepEqual(pressedOn(run, board), [], board);
		for (const key of keysOf(run, board))
			assert.equal(buttonOf(key).getAttribute('aria-pressed'), null);
	}
	assert.equal(
		run.$('lo-changed').textContent,
		said('layout_optimizer.result.changed', { count: 2 })
	);
	assert.equal(
		keyOf(run, 'lo-result-board', 'KeyA').textContent,
		keyOf(run, 'lo-start-board', 'KeyS').textContent
	);
});
