// packages/analysis/analyzer/tests/common/unit/analysers/keygen_key_pairs.test.cjs

/**
 * ==============================================================================
 * MODULE: keygen's Key, Pair And Triple Penalties
 * DESCRIPTION:
 * A referee written from the documented formula reads keygen's penalties off a
 * hand-drawn keyboard, where a finger is a rank from the pinky (0) to the thumb
 * (4). Every key, every ordered pair and every ordered triple of the board must
 * cost what the referee says, on keygen's fingering and on a user's.
 *
 * WHAT IS CHECKED:
 * 1. The base cost of each key, letters and Shift layer alike.
 * 2. Same finger, long jumps, twists of the pinky and the ring, rolls.
 * 3. Roll reversals, three-row twists and long-jump sandwiches.
 * 4. The same penalties when the user's finger model fingers the keys.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { randomNumbers } = require('../lib/analysis_scores_oracles.cjs');

const check = createChecks('analysers: keygen_key_pairs');

// keygen's board has a left thumb key that its own character map leaves without
// a physical key; the tests give it one, so that both thumbs type.
const LEFT_THUMB_POSITION = 32;
const LEFT_THUMB_CODE = 'IntlBackslash';
const { scores } = loadAnalysis({
	change(data) {
		data.analysers.keygen.model.pos_to_code[LEFT_THUMB_POSITION] = LEFT_THUMB_CODE;
	}
});

// =================================
// ======= 1/ The keyboard =========
// =================================

const PINKY = 0;
const RING = 1;
const MIDDLE = 2;
const INDEX = 3;
const THUMB = 4;

/**
 * One row of keygen's board: physical keys, base and Shift characters, ranks
 * of the fingers, how many keys the left hand has, columns next to the middle
 * of the board and base costs.
 */
const BOARD = [
	{
		row: 'top',
		codes: 'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft'.split(' '),
		base: 'qwertyuiop-',
		shift: 'QWERTYUIOP_',
		ranks: [0, 1, 2, 3, 3, 3, 3, 2, 1, 0, 0],
		centre: [4, 5],
		costs: [3, 1, 1, 1.5, 3, 3, 1.5, 1, 1, 3, 4]
	},
	{
		row: 'home',
		codes: 'KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote'.split(' '),
		base: "asdfghjkl;'",
		shift: 'ASDFGHJKL:"',
		ranks: [0, 1, 2, 3, 3, 3, 3, 2, 1, 0, 0],
		centre: [4, 5],
		costs: [0.5, 0.5, 0, 0, 1.5, 1.5, 0, 0, 0.5, 0.5, 2]
	},
	{
		row: 'bottom',
		codes: 'KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash'.split(' '),
		base: 'zxcvbnm,./',
		shift: 'ZXCVBNM<>?',
		ranks: [0, 1, 2, 3, 3, 3, 3, 2, 1, 0],
		centre: [4, 5],
		costs: [2, 2, 1.5, 1.5, 2.5, 2.5, 1.5, 1.5, 2, 2]
	}
];
const LEFT_KEYS_PER_ROW = 5;

const ROWS = {};
const KEYS = [];
for (const { row, codes, base, shift, ranks, centre, costs } of BOARD)
	codes.forEach((code, column) => {
		ROWS[code] = [base[column], shift[column], null, null];
		KEYS.push({
			code,
			char: base[column],
			shifted: shift[column],
			row,
			rank: ranks[column],
			hand: column < LEFT_KEYS_PER_ROW ? 'left' : 'right',
			centre: centre.includes(column),
			cost: costs[column]
		});
	});
// The thumbs' row: a left key and Space, both free.
for (const [code, char, hand] of [
	[LEFT_THUMB_CODE, '=', 'left'],
	['Space', ' ', 'right']
]) {
	ROWS[code] = [char, null, null, null];
	KEYS.push({
		code,
		char,
		shifted: null,
		row: 'thumb',
		rank: THUMB,
		hand,
		centre: false,
		cost: 0
	});
}
const LAYOUT = { id: 'keygen_board', rows: ROWS };

// A user's model that puts each finger, thumb included, on every row of the
// left half, and a ring finger on the thumb row.
const USER_FINGERS = {
	KeyT: 'lt',
	KeyG: 'lt',
	KeyB: 'lt',
	[LEFT_THUMB_CODE]: 'lr'
};
const USER_KEYS = KEYS.map((key) => {
	const own = { KeyT: THUMB, KeyG: THUMB, KeyB: THUMB, [LEFT_THUMB_CODE]: RING }[key.code];
	// The engine's board has Space under the left thumb.
	if (key.code === 'Space') return { ...key, hand: 'left' };
	return own === undefined ? key : { ...key, rank: own };
});
const MODES = [
	{ name: "keygen's fingering", keys: KEYS, options: {} },
	{
		name: "a user's fingering",
		keys: USER_KEYS,
		options: { fingering: 'custom', profile: { fingers: USER_FINGERS } }
	}
];

// ================================
// ======= 2/ The referee =========
// ================================

const oppositeRows = (a, b) =>
	(a.row === 'top' && b.row === 'bottom') || (a.row === 'bottom' && b.row === 'top');
const ranksAre = (a, b, one, other) =>
	(a.rank === one && b.rank === other) || (a.rank === other && b.rank === one);

/**
 * Whether a jump over the home row is on neighbouring fingers: pinky and ring,
 * ring and middle, or an index reaching up after a longer finger was down.
 */
const jumpsBeside = (first, second) =>
	ranksAre(first, second, PINKY, RING) ||
	ranksAre(first, second, RING, MIDDLE) ||
	(second.rank === INDEX && second.row === 'top' && (first.rank === MIDDLE || first.rank === RING));

/** Whether the pinky is stretched above the ring, whichever types first. */
function twists(first, second) {
	if (!ranksAre(first, second, PINKY, RING)) return false;
	const [pinky, ring] = first.rank === PINKY ? [first, second] : [second, first];
	return pinky.row === 'top' && (ring.row === 'home' || ring.row === 'bottom');
}

/** The penalties of a key after another one, by part. */
function pairPenalties(first, second) {
	const out = {};
	if (first.hand !== second.hand) return out;
	const oneFinger = first.rank === second.rank;
	if (oneFinger && first.code !== second.code)
		out.same_finger = 5 + 5 * [first, second].filter((key) => key.centre).length;
	if (oppositeRows(first, second)) {
		out.long_jump_hand = 1;
		if (oneFinger) out.long_jump = 10;
		if (jumpsBeside(first, second)) out.long_jump_consecutive = 5;
	}
	if (twists(first, second)) out.pinky_ring_twist = 10;
	// A roll goes out when the rank falls and in when it rises; one that starts
	// on the thumb is no roll out.
	if (second.rank < first.rank && first.rank !== THUMB) out.roll_out = 0.125;
	if (second.rank > first.rank) out.roll_in = -0.125;
	return out;
}

/** The penalties of the last of three keys that needs the first two. */
function triplePenalties(first, second, third) {
	const out = {};
	if (first.hand === third.hand && first.rank === third.rank && oppositeRows(first, third))
		out.long_jump_sandwich = 3;
	if (first.hand !== second.hand || second.hand !== third.hand) return out;
	if (second.rank === PINKY && ranksAre(first, third, RING, MIDDLE)) out.roll_reversal = 20;
	const falls = first.rank > second.rank && second.rank > third.rank;
	const rises = first.rank < second.rank && second.rank < third.rank;
	if (second.row === 'home' && oppositeRows(first, third) && (falls || rises)) out.twist = 10;
	return out;
}

const PAIR_PARTS = [
	'same_finger',
	'long_jump_hand',
	'long_jump',
	'long_jump_consecutive',
	'pinky_ring_twist',
	'roll_out',
	'roll_in'
];
const TRIPLE_PARTS = ['roll_reversal', 'twist', 'long_jump_sandwich'];

// ================================
// ======= 3/ Every key ===========
// ================================

/**
 * Tables whose length is one character keygen does not know, so that a part
 * is the plain sum of its penalties.
 */
const oneCharacterLong = (tables) => ({
	chars: { '#': 1 },
	bigrams: {},
	breaks: { chars: {}, bigrams: {} },
	...tables
});

check('each key costs its base penalty, on the base and on the Shift layer', () => {
	for (const key of KEYS)
		for (const char of [key.char, key.shifted]) {
			if (char === null) continue;
			const got = scores.score('keygen', LAYOUT, { chars: { [char]: 4 }, bigrams: {} });
			// Four runs of one key, joined by three line breaks: 4 costs over 7.
			assert.equal(got.parts.base, (4 * key.cost) / 7, char);
			assert.equal(got.value, got.parts.base, char);
		}
});

// ====================================
// ======= 4/ Every pair of keys =======
// ====================================

for (const { name, keys, options } of MODES)
	check(`the pairs of each key cost what the referee says, on ${name}`, () => {
		for (const first of keys) {
			const bigrams = {};
			const expected = Object.fromEntries(PAIR_PARTS.map((part) => [part, 0]));
			keys.forEach((second, i) => {
				// A count of its own for each pair: no two errors cancel.
				const n = 1 + i * i;
				bigrams[first.char + second.char] = n;
				for (const [part, penalty] of Object.entries(pairPenalties(first, second)))
					expected[part] += penalty * n;
			});
			const { parts } = scores.score('keygen', LAYOUT, oneCharacterLong({ bigrams }), options);
			// Every penalty is a multiple of 1/8: the sums are exact.
			for (const part of PAIR_PARTS)
				assert.equal(parts[part], expected[part], `${part} after "${first.char}"`);
		}
	});

// ======================================
// ======= 5/ Every triple of keys =======
// ======================================

// The whole left half, and the keys of the right hand the sandwiches need: an
// index of the other hand above and below, and a neutral key.
const TRIPLE_KEYS = 'qwertasdfgzxcvb= umk';

for (const { name, keys, options } of MODES)
	check(`the triples of keys cost what the referee says, on ${name}`, () => {
		const used = keys.filter((key) => TRIPLE_KEYS.includes(key.char));
		assert.equal(used.length, TRIPLE_KEYS.length);
		// A count of its own for each triple, so that no two errors cancel.
		const next = randomNumbers(1);
		const trigrams = {};
		const expected = Object.fromEntries(TRIPLE_PARTS.map((part) => [part, 0]));
		for (const first of used)
			for (const second of used)
				for (const third of used) {
					const n = 1 + (next() % 1000003);
					trigrams[first.char + second.char + third.char] = n;
					for (const [part, penalty] of Object.entries(triplePenalties(first, second, third)))
						expected[part] += penalty * n;
				}
		const { parts, value } = scores.score(
			'keygen',
			LAYOUT,
			oneCharacterLong({ trigrams }),
			options
		);
		for (const part of TRIPLE_PARTS) {
			assert.ok(expected[part] > 0, `${part} is never met`);
			assert.equal(parts[part], expected[part], part);
		}
		// Integer sums: the value is the three parts' own, nothing else.
		assert.equal(value, expected.roll_reversal + expected.twist + expected.long_jump_sandwich);
	});

check('a left thumb key the user model lacks stays on the left hand', () => {
	// The Corne has no IntlBackslash: keygen's own left thumb keeps « = », and
	// « a », on the user's left pinky, rolls in to it: both are on one hand.
	const tables = oneCharacterLong({ bigrams: { 'a=': 1 } });
	const { value } = scores.score('keygen', LAYOUT, tables, {
		keyboard: 'corne',
		fingering: 'custom'
	});
	assert.equal(value, -0.125);
});
