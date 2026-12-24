// packages/analysis/optimizer/tests/web/unit/page_key_places.test.js

/**
 * ==============================================================================
 * MODULE: Key Places in Words Tests
 * DESCRIPTION:
 * A key's name says where it is by the row and the rank a reader sees. Boards
 * whose columns are staggered draw one row at several heights, and each height
 * used to count as a row: Space was on row 23 of the ErgoDox. The rule is one
 * (fingering_editor.js), which the Optimiser, the Comparer and the fingering editor
 * all read.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { keyOf, nameOf } = require('./support/boards.js');
const { change, openPage } = require('./support/optimizer_page.js');

const page = openPage();
const { keyPlaces } = page.window.LAYOUT_ANALYSIS_FINGERING;

/** The codes of a board as its rows in words, each from the left. */
function rowsOf(keyboard, shown = (code) => !code.startsWith('Shift')) {
	const board = page.E.keyboard(keyboard);
	const places = keyPlaces(board, board.codes.filter(shown));
	const rows = [];
	for (const [code, { row, column }] of places) (rows[row - 1] ||= [])[column - 1] = code;
	return rows.map((row) => row.join(' ').replace(/Key|Digit/g, ''));
}

/** The row and the rank the Optimiser's fixed-keys board says of a key. */
const said = (code) =>
	/\|column=(\d+)\|row=(\d+)$/
		.exec(nameOf(keyOf(page, 'lo-pin-board', code)))
		.slice(1)
		.reverse()
		.map(Number);

test('a row-staggered board has its five rows', () => {
	assert.deepEqual(rowsOf('iso').slice(1), [
		'Q W E R T Y U I O P BracketLeft BracketRight',
		'CapsLock A S D F G H J K L Semicolon Quote Backslash',
		'IntlBackslash Z X C V B N M Comma Period Slash',
		'Space AltRight'
	]);
});

test('a column-staggered board has the rows of its fingers, then its thumbs', () => {
	assert.deepEqual(rowsOf('corne'), [
		'Q W E R T Y U I O P',
		'A S D F G H J K L Semicolon Quote',
		'Z X C V B N M Comma Period Slash',
		'NonConvert Space Convert KanaMode AltRight'
	]);
});

test('a split board with tall inner keys keeps them on the row they begin', () => {
	assert.deepEqual(
		rowsOf('ergodox', (code) => /^(Key|Digit|Left|Right)(?!Thumb)/.test(code)),
		[
			'LeftOuterNumber 1 2 3 4 5 6 7 8 9 0 RightOuterNumber',
			'LeftOuterTop Q W E R T LeftInnerTop RightInnerTop Y U I O P',
			'LeftOuterHome A S D F G H J K L RightOuterHome',
			'LeftOuterBottom Z X C V B LeftInnerBottom RightInnerBottom N M RightOuterBottom',
			'LeftLowerOuter LeftLowerPinky LeftLowerRing LeftLowerMiddle RightLowerIndex RightLowerOuter'
		]
	);
});

test('the Optimiser says a key’s place by those rows on every kind of board', () => {
	for (const [keyboard, places] of [
		['iso', { KeyQ: [2, 1], KeyF: [3, 4] }],
		['corne', { KeyQ: [1, 1], KeyE: [1, 3], KeyF: [2, 4], Space: [4, 2] }],
		['ergodox', { KeyE: [2, 4], KeyF: [3, 5], KeyJ: [3, 8] }]
	]) {
		change(page.$('lo-keyboard'), keyboard);
		for (const [code, place] of Object.entries(places))
			assert.deepEqual(said(code), place, `${code} on ${keyboard}`);
	}
});
