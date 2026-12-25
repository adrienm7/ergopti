// packages/analysis/optimizer/tests/web/unit/support/boards.js

/**
 * ==============================================================================
 * MODULE: Keyboard Boards of the Page
 * DESCRIPTION:
 * How a test reads and presses the keys of a board of the Optimiser page, as the
 * reader does: by their names, their pressed state and their buttons.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { change, said } = require('./optimizer_page.js');

const SAVED = 'ergopti.layout_optimizer.v1';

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

module.exports = {
	buttonOf,
	choose,
	keyOf,
	keysOf,
	nameOf,
	named,
	outlinedOn,
	place,
	press,
	pressedOn
};
