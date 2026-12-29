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

/** What a board must write without holding a key; the other accents wait under a long press. */
const CHARACTERS = Object.freeze([..."abcdefghijklmnopqrstuvwxyzéèêàç',.-?!"]);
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

/**
 * The sides a slide goes to: four, each with a quarter of the circle at least. A thumb misses one slide in
 * twenty-four among eight sides, one in a hundred and eighty among four (slide-errors.cjs).
 */
const WIDE = ['n', 'e', 's', 'w'];

/** The digits of a telephone and the signs around them, on four columns. */
const FOUR_BY_FOUR = [
	[
		{ tap: '1', n: '°' },
		{ tap: '2', n: '^' },
		{ tap: '3', n: '`' },
		{ tap: '(', e: ')', n: '[', s: ']' }
	],
	[
		{ tap: '4', w: '«', e: '»' },
		{ tap: '5', n: '"', s: "'" },
		{ tap: '6', n: '~' },
		{ tap: '+', n: '×', e: '=' }
	],
	[
		{ tap: '7', n: '#', s: '@' },
		{ tap: '8' },
		{ tap: '9', n: '%', s: '&' },
		{ tap: '-', n: '_', e: '÷', s: '|' }
	],
	[
		{ tap: '*', n: '$' },
		{ tap: '0', n: '€', s: '£' },
		{ tap: '/', n: '\\', e: ':', s: ';' },
		{ tap: '<', e: '>', n: '{', s: '}' }
	]
];
/** The keys that write nothing, side by side under the letters. */
const under = (y) => [
	doing('shift', 0, y, 0.55),
	doing('alt', 0.55, y, 0.55),
	doing('star', 1.1, y, 0.55),
	doing('space', 1.65, y, 1.25),
	doing('back', 2.9, y, 0.55),
	doing('enter', 3.45, y, 0.55)
];
const ONE_THUMB = {
	columns: 4,
	rows: 5,
	row: 54,
	most: 104,
	thumbs: 1,
	slides: WIDE,
	keys: [
		...FOUR_BY_FOUR.flatMap((row, y) => row.map((numbers, x) => letters(x, y, { numbers }))),
		...under(4)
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
	slides: WIDE,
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
	slides: WIDE,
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

/** Twelve sectors as on a clock and four in the middle, all near where the thumb rests. */
const HOURS = 12;
const QUARTERS = 4;
const WHEEL_SIZE = 3.4;
const WHEEL_INNER = 0.78;
const sector = (turn, of, inner, outer, numbers) => ({
	x: WHEEL_SIZE / 2 - outer,
	y: WHEEL_SIZE / 2 - outer,
	w: 2 * outer,
	h: 2 * outer,
	shape: 'sector',
	turn: turn / of,
	share: 1 / of,
	inner,
	numbers
});
const HOUR_SIGNS = ['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', '-', '+'];
const HOUR_MORE = [
	{ n: '°' },
	{ n: '#' },
	{ n: '@' },
	{ n: '(', s: ')' },
	{ n: '[', s: ']' },
	{ n: '{', s: '}' },
	{ n: '%', s: '&' },
	{ n: '<', s: '>' },
	{ n: '«', s: '»' },
	{ n: '^', s: '~' },
	{ n: '_', s: '=' },
	{ n: '×', s: '÷' }
];
const WHEEL = {
	columns: 4.5,
	rows: 4.4,
	row: 66,
	most: 80,
	thumbs: 1,
	slides: WIDE,
	keys: [
		...HOUR_SIGNS.map((tap, i) =>
			sector(i, HOURS, WHEEL_INNER, WHEEL_SIZE / 2, { tap, ...HOUR_MORE[i] })
		),
		...[
			{ tap: '/', n: '\\' },
			{ tap: '€', n: '$', s: '£' },
			{ tap: '*', n: '"' },
			{ tap: ':', n: ';', s: '|' }
		].map((numbers, i) => sector(i + 0.5, QUARTERS, 0, WHEEL_INNER, numbers)),
		doing('back', 3.5, 0, 1, 1.1),
		doing('alt', 3.5, 1.1, 1, 1.1),
		doing('shift', 3.5, 2.2, 1, 1.1),
		doing('star', 0, 3.4),
		doing('space', 1, 3.4, 2.5),
		doing('enter', 3.5, 3.3, 1, 1.1)
	]
};

/** Few huge keys whose word the dictionaries find: a slide writes one letter of the key for certain. */
const NINE = {
	columns: 4,
	rows: 4,
	row: 64,
	most: 104,
	thumbs: 1,
	guess: true,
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
		...under(3)
	]
};
/** The keys under those of a board whose keys are only a part of a letter: it has no layer of signs. */
const below = (y) => [
	doing('shift', 0, y, 0.65),
	doing('star', 0.65, y, 0.6),
	doing('space', 1.25, y, 1.45),
	doing('back', 2.7, y, 0.65),
	doing('enter', 3.35, y, 0.65)
];
/** A key that gives a signal, such as the dot of the Morse code: Way.java makes letters of them. */
const signal = (text, x, y, w, h) => ({ signal: text, x, y, w, h });
const waiting = (way, rows, keys) => ({
	columns: 4,
	rows,
	row: 64,
	most: 104,
	thumbs: 1,
	way,
	keys
});
const MORSE_TWO = waiting('morse', 3, [
	signal('.', 0, 0, 2, 2),
	signal('-', 2, 0, 2, 2),
	...below(2)
]);
/** A short press is a dot, a long one a dash. */
const MORSE_ONE = waiting('morse', 3, [signal('_', 0, 0, 4, 2), ...below(2)]);

/**
 * A large area where a letter is drawn, and the signs that a drawing would confuse on keys of their own. After the key of
 * the signs the area reads digits.
 */
const PEN = {
	columns: 4,
	rows: 4,
	row: 64,
	most: 130,
	thumbs: 1,
	way: 'pen',
	keys: [
		{ ...signal('~', 0, 0, 4, 2.3), other: '#' },
		doing('alt', 0, 2.3, 0.8, 0.85),
		{ tap: 'é', slides: { n: 'è', e: 'ê', w: 'à', s: 'ç' }, numbers: { tap: '@', n: '/', s: '_' } },
		{ tap: "'", slides: { n: '"', e: '-' }, numbers: { tap: '(', e: ')', n: '+', s: '=' } },
		{ tap: ',', slides: { n: ';', s: ':' }, numbers: { tap: '%', n: '€', s: '#' } },
		{ tap: '.', slides: { n: '?', s: '!', e: '…' }, numbers: { tap: '&', n: '*' } },
		...below(3.15).map((key) => ({ ...key, h: 0.85 }))
	].map((key, i) => (key.tap ? { x: 0.8 * (i - 1), y: 2.3, w: 0.8, h: 0.85, ...key } : key))
};

/**
 * A circle where the finger rests, and six sides around it: a loop out and back writes a letter (loops.cjs). It sits
 * as the wheel does, near where one thumb rests. After the key of the signs the loops write digits and signs.
 */
const LOOPS = {
	columns: 4.5,
	rows: 4.4,
	row: 66,
	most: 80,
	thumbs: 1,
	way: 'loops',
	keys: [
		{ ...signal('@', 0, 0, 3.5, 3.4), shape: 'disc', other: '%' },
		doing('back', 3.5, 0, 1, 1.1),
		doing('alt', 3.5, 1.1, 1, 1.1),
		doing('shift', 3.5, 2.2, 1, 1.1),
		doing('star', 0, 3.4),
		doing('space', 1, 3.4, 2.5),
		doing('enter', 3.5, 3.3, 1, 1.1)
	],
	/** What the loops write besides the characters of every board: with them no loop is empty. */
	more: [...'ùôîâû'],
	/** After the key of the signs, the shortest loops first. */
	numbers: [...'1234567890@-/:()";+=€%&*#_<>[]{}«»…°\\|~^$£']
};

/** The six dots of a braille cell, three for each hand; the fingers that press together make one letter. */
const BRAILLE = {
	columns: 4,
	rows: 4,
	row: 64,
	most: 130,
	split: 2,
	thumbs: 2,
	way: 'braille',
	keys: [
		...['1', '2', '3'].map((dot, y) => signal(dot, 0, y, 2, 1)),
		...['4', '5', '6'].map((dot, y) => signal(dot, 2, y, 2, 1)),
		doing('shift', 0, 3, 0.65),
		doing('star', 0.65, 3, 0.6),
		doing('back', 1.25, 3, 0.75),
		doing('space', 2, 3, 1.35),
		doing('enter', 3.35, 3, 0.65)
	]
};

/**
 * One button is enough: the rows light up one after the other, then the keys of the row chosen. A key costs the steps
 * before it, so the most frequent ones are near the first corner. The shares of the keys that write nothing are ours:
 * one character in thirty is erased, one in twenty-five is a capital.
 */
const SCAN = {
	columns: 8,
	rows: 6,
	row: 46,
	most: 100,
	thumbs: 1,
	way: 'scan',
	doing: { space: null, back: 1 / 30, shift: 1 / 25, star: 1 / 60, alt: 1 / 80, enter: 1 / 100 },
	/** After the key of the signs, on the letters in the order the light meets them. */
	numbers: [...'0123456789@/:;()"+=%€&*#_<>[]{}°«»']
};

/** Eight fingers on an open screen, four for each hand, a little lower at the edges as the fingers are. */
const CHORDS = {
	columns: 8,
	rows: 4,
	row: 64,
	most: 100,
	split: 4,
	thumbs: 2,
	way: 'chords',
	keys: [
		...[0.5, 0.15, 0, 0.25, 0.25, 0, 0.15, 0.5].map((y, x) => signal(String(x + 1), x, y, 1, 2.4)),
		doing('shift', 0, 3),
		doing('star', 1, 3),
		doing('back', 2, 3, 2),
		doing('space', 4, 3, 3),
		doing('enter', 7, 3)
	]
};

/** What a slide down writes there, from the first key: no letter is below its group. */
const BELOW = ["'", ',', '.', '-', '?', '!', ':', ';', '…', '(', ')', '"'];

module.exports = {
	BELOW,
	BRAILLE,
	CHARACTERS,
	CHORDS,
	HONEYCOMB,
	LOOPS,
	MORSE_ONE,
	MORSE_TWO,
	NINE,
	ONE_THUMB,
	PAIRS,
	PEN,
	SCAN,
	TWELVE,
	TWO_THUMBS,
	WHEEL
};
