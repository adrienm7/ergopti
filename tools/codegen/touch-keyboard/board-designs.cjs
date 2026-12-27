// tools/codegen/touch-keyboard/board-designs.cjs

/**
 * ==============================================================================
 * MODULE: Board Designs
 * DESCRIPTION:
 * The boards of big keys before their letters are placed: where each key is, what
 * it looks like, which keys do something else, and the digits and signs of its
 * second layer. build-boards.cjs places the letters and writes the files.
 *
 * FEATURES & RATIONALE:
 * 1. Positions are in columns and rows; a design says how high a row is and how
 *    wide a column may become, in dp, so one design serves every screen.
 * 2. A key is a rectangle, a hexagon or a sector of a ring. The shape is only how a
 *    key looks and which key is the nearest: all of them take the same gestures.
 * ==============================================================================
 */

'use strict';

const { DIRECTIONS } = require('./thumb-model.cjs');

/** What a board must write without holding a key; the other accents wait under a long press. */
const CHARACTERS = Object.freeze([..."abcdefghijklmnopqrstuvwxyzéèêàçùâîôû',.-?!"]);
/** The ten digits on nine keys, as on a telephone: 0 is under 8, one slide down. */
const PAD = ['1', '2', '3', '4', '5', '6', '7', '8', '9'];
/** The signs around the digits: what opens points left and what closes points right, always on one key. */
const PAD_SIGNS = [
	{ w: '(', e: ')', n: '°', s: '~' },
	{ w: '[', e: ']', n: '^', s: '|' },
	{ w: '{', e: '}', n: '`', s: '\\' },
	{ w: '«', e: '»', n: '#', s: '"' },
	{ w: '<', e: '>', n: '+', s: '-' },
	{ w: '…', e: ':', n: '@', s: ';' },
	{ w: '/', e: '*', n: '_', s: '€' },
	{ w: '×', e: '÷', n: '=', s: '0' },
	{ w: '%', e: '&', n: '$', s: '£' }
];

/** A key that writes. */
const letters = (x, y, more = {}) => ({ x, y, w: 1, h: 1, ...more });
/** A key that does something: the names are those of arrangements.json. */
const doing = (does, x, y, w = 1, h = 1) => ({ does, x, y, w, h });
/** The telephone's keys, from this column. */
const pad = (from, numbers) =>
	PAD.map((digit, i) =>
		letters(
			from + (i % 3),
			Math.floor(i / 3),
			numbers ? { numbers: { tap: digit, ...PAD_SIGNS[i] } } : {}
		)
	);

/** The gestures of a key: a touch and the slides to these sides. */
const EVERYWHERE = DIRECTIONS;

const ONE_THUMB = {
	columns: 4,
	rows: 4,
	row: 64,
	most: 104,
	thumbs: 1,
	slides: EVERYWHERE,
	keys: [
		...pad(0, true),
		doing('back', 3, 0),
		doing('alt', 3, 1),
		doing('shift', 3, 2),
		doing('star', 0, 3),
		doing('space', 1, 3, 2),
		doing('enter', 3, 3)
	]
};

/** The second hand has the signs only: its first hand has the digits. */
const SECOND = PAD_SIGNS.map((_, i) => ({ tap: ['.', ',', '?', "'", ':', '!', '-', '/', '@'][i] }));
const TWO_THUMBS = {
	columns: 8,
	rows: 4,
	row: 64,
	most: 84,
	split: 4,
	thumbs: 2,
	slides: EVERYWHERE,
	keys: [
		...pad(0, true),
		doing('shift', 3, 0),
		doing('alt', 3, 1),
		doing('undo', 3, 2),
		doing('emoji', 0, 3),
		doing('space', 1, 3, 2),
		doing('star', 3, 3),
		...SECOND.map((numbers, i) => letters(5 + (i % 3), Math.floor(i / 3), { numbers })),
		doing('back', 4, 0),
		doing('word', 4, 1),
		doing('clips', 4, 2),
		doing('left', 4, 3),
		doing('space', 5, 3, 2),
		doing('enter', 7, 3)
	]
};

/** Two neighbors of the Ergopti layout on each key: the arrangement stays the one already known. */
const PAIR_DIGITS = [
	[
		{ tap: '(', e: ')' },
		{ tap: '[', e: ']' },
		{ tap: '{', e: '}' },
		{ tap: '«', e: '»' },
		{ tap: '<', e: '>' }
	],
	[
		{ tap: '1', e: '2' },
		{ tap: '3', e: '4' },
		{ tap: '5', e: '6' },
		{ tap: '7', e: '8' },
		{ tap: '9', e: '0' }
	],
	[
		{ tap: '@', e: '#' },
		{ tap: '€', e: '%' },
		{ tap: '+', e: '=' },
		{ tap: '-', e: '_' },
		{ tap: '/', e: '*' }
	]
];
const PAIRS = {
	columns: 5,
	rows: 4,
	row: 58,
	most: 120,
	thumbs: 2,
	keys: [
		...PAIR_DIGITS.flatMap((row, y) => row.map((numbers, x) => letters(x, y, { numbers }))),
		doing('shift', 0, 3, 0.75),
		doing('alt', 0.75, 3, 0.65),
		doing('star', 1.4, 3, 0.65),
		doing('space', 2.05, 3, 1.45),
		doing('back', 3.5, 3, 0.75),
		doing('enter', 4.25, 3, 0.75)
	]
};

/** Hexagons that stand on a point: a row is three quarters of their height below the one before. */
const HEXAGON_ROW = 3 / 4;
const HEXAGON_SIGNS = [
	['1', '2', '3', '4', '5', '6'],
	['7', '8', '9', '0', '-'],
	['@', '#', '€', '%', '/', '=']
];
const HEXAGON_MORE = [
	[
		{ w: '(', e: ')' },
		{ w: '[', e: ']' },
		{ w: '{', e: '}' },
		{ w: '<', e: '>' },
		{ w: '«', e: '»' },
		{ w: '…', e: '°' }
	],
	[
		{ w: '*', e: '+' },
		{ w: '"', e: ';' },
		{ w: ':', e: '~' },
		{ w: '|', e: '\\' },
		{ w: '_', e: '–' }
	],
	[{ w: '^', e: '`' }, { w: '§', e: '&' }, { w: '$', e: '£' }, { w: '×', e: '÷' }, {}, {}]
];
const HONEYCOMB = {
	columns: 6,
	rows: 3.5,
	row: 72,
	most: 90,
	thumbs: 2,
	slides: ['ne', 'e', 'se', 'sw', 'w', 'nw'],
	keys: [
		...HEXAGON_SIGNS.flatMap((row, y) =>
			row.map((tap, x) =>
				letters(x + (y % 2) / 2, y * HEXAGON_ROW, {
					shape: 'hexagon',
					numbers: { tap, ...HEXAGON_MORE[y][x] }
				})
			)
		),
		doing('shift', 0, 2.65, 0.9, 0.85),
		doing('alt', 0.9, 2.65, 0.8, 0.85),
		doing('star', 1.7, 2.65, 0.8, 0.85),
		doing('space', 2.5, 2.65, 1.7, 0.85),
		doing('back', 4.2, 2.65, 0.9, 0.85),
		doing('enter', 5.1, 2.65, 0.9, 0.85)
	]
};

/** A disc and eight sectors around it, all as near to the middle where the thumb rests. */
const WHEEL_MIDDLE = 1.5;
const WHEEL_INNER = 0.55;
/** A sector is too small to show eight letters around its own. */
const PLAIN = ['n', 'e', 's', 'w'];
const WHEEL = {
	columns: 4,
	rows: 4,
	row: 64,
	most: 88,
	thumbs: 1,
	slides: EVERYWHERE,
	keys: [
		letters(WHEEL_MIDDLE - WHEEL_INNER, WHEEL_MIDDLE - WHEEL_INNER, {
			w: 2 * WHEEL_INNER,
			h: 2 * WHEEL_INNER,
			shape: 'disc',
			numbers: { tap: '5', ...PAD_SIGNS[4] }
		}),
		...DIRECTIONS.map((_, i) => ({
			x: 0,
			y: 0,
			w: 3,
			h: 3,
			shape: 'sector',
			turn: i,
			inner: WHEEL_INNER,
			slides: PLAIN,
			numbers: {
				tap: ['2', '3', '6', '9', '8', '7', '4', '1'][i],
				...PAD_SIGNS[[1, 2, 5, 8, 7, 6, 3, 0][i]]
			}
		})),
		doing('back', 3, 0),
		doing('alt', 3, 1),
		doing('shift', 3, 2),
		doing('star', 0, 3),
		doing('space', 1, 3, 2),
		doing('enter', 3, 3)
	]
};

/** Few huge keys whose word the dictionaries find: a slide writes one letter of the key for certain. */
const NINE = { ...ONE_THUMB, guess: true };
const TWELVE = {
	columns: 4,
	rows: 4,
	row: 64,
	most: 104,
	thumbs: 1,
	guess: true,
	keys: [
		...Array.from({ length: 12 }, (_, i) => {
			const [x, y] = [i % 4, Math.floor(i / 4)];
			const digit = x < 3 ? PAD[y * 3 + x] : ['-', '0', '='][y];
			return letters(x, y, {
				numbers: { tap: digit, ...(x < 3 ? PAD_SIGNS[y * 3 + x] : {}) }
			});
		}),
		doing('alt', 0, 3, 0.5),
		doing('shift', 0.5, 3, 0.5),
		doing('star', 1, 3, 0.5),
		doing('space', 1.5, 3, 1.5),
		doing('back', 3, 3, 0.5),
		doing('enter', 3.5, 3, 0.5)
	]
};
/** Where the letters of a key are written around it, by how many they are, in the order they are read. */
const FAN = [
	[],
	[],
	['w', 'e'],
	['w', 'n', 'e'],
	['w', 'nw', 'ne', 'e'],
	['w', 'nw', 'n', 'ne', 'e']
];

/** What a slide down writes there, from the first key: no letter is below its group. */
const BELOW = ["'", ',', '.', '-', '?', '!', ':', ';', '…', '(', ')', '"'];

module.exports = {
	BELOW,
	CHARACTERS,
	FAN,
	HONEYCOMB,
	NINE,
	ONE_THUMB,
	PAIRS,
	TWELVE,
	TWO_THUMBS,
	WHEEL
};
