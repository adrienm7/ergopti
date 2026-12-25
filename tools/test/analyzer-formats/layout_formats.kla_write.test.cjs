// tools/test/analyzer-formats/layout_formats.kla_write.test.cjs

/**
 * ==============================================================================
 * MODULE: KLA Writing Behaviour
 * DESCRIPTION:
 * The Keyboard Layout Analyzer JSON toKla writes: the european board with the
 * engine's fingering, or KLA's ErgoDox board when the layout types on keys
 * only the ErgoDox has.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { DATA, formats, plain } = require('./layout_formats.writers_fixtures.cjs');

const F = formats();
const same = (actual, expected, what) => assert.deepStrictEqual(plain(actual), expected, what);
const FINGERING = DATA.model.fingerings.standard;
const KLA_FINGER = { lp: 1, lr: 2, lm: 3, li: 4, lt: 5, rt: 6, ri: 7, rm: 8, rr: 9, rp: 10 };
const FIELDS = ['primary', 'shift', 'altGr', 'shiftAltGr'];
const cp = (char) => char.codePointAt(0);
const layout = (rows, extra = {}) => ({ id: 'k', rows, dead: {}, ...extra });

// ==================================
// ======= 1/ European board ========
// ==================================

/** KLA's european board: the primary of each key that types no character. */
const EUROPEAN_SPECIALS = {
	13: 8,
	14: 9,
	27: 13,
	28: 20,
	41: 16,
	53: -16,
	54: 17,
	55: -91,
	56: 18,
	58: -18,
	59: -91,
	60: -93,
	61: 17
};

function european() {
	const out = F.toKla(
		layout(
			{
				KeyQ: ['q', 'Q', 'æ', '😀'],
				KeyW: ['ab', { dead: 'x' }, null, null],
				IntlBackslash: ['<', '>', null, null],
				Space: [' ', null, null, null],
				IntlRo: ['r', null, null, null],
				AltRight: ['x', null, null, null]
			},
			{ name: 'Mine' }
		),
		{ KeyQ: 'lp', KeyW: 'lr', IntlBackslash: 'li', Space: 'rt' }
	);
	same([out.label, out.author, out.keyboardType], ['Mine', '', 'european']);
	same(out.fingerStart, {
		1: 29,
		2: 30,
		3: 31,
		4: 32,
		5: 57,
		6: 57,
		7: 35,
		8: 36,
		9: 37,
		10: 38
	});
	const expected = Array.from({ length: 62 }, (_, id) => ({
		id,
		primary: EUROPEAN_SPECIALS[id] ?? -1,
		shift: -1,
		altGr: -1,
		shiftAltGr: -1,
		finger: 1
	}));
	// A character goes to its key; a dead key or several characters do not.
	Object.assign(expected[15], {
		primary: cp('q'),
		shift: cp('Q'),
		altGr: cp('æ'),
		shiftAltGr: 0x1f600
	});
	expected[16].finger = 2;
	Object.assign(expected[42], { primary: cp('<'), shift: cp('>'), finger: 4 });
	Object.assign(expected[57], { primary: cp(' '), finger: 6 });
	same(out.keys, expected);
	assert.equal(F.toKla(layout({}), FINGERING).label, 'k');
	// A fifth cell has no field.
	same(F.toKla(layout({ KeyQ: ['q', null, null, null, 'z'] }), FINGERING).keys[15], {
		id: 15,
		primary: cp('q'),
		shift: -1,
		altGr: -1,
		shiftAltGr: -1,
		finger: 1
	});
}

// ================================
// ======= 2/ ErgoDox board =======
// ================================

/** Every ErgoDox index with the code it is written for (KLA_KEYS and the thumbs). */
const THUMB_INDEX = {
	LeftThumbUpperOuter: 64,
	LeftThumbUpperInner: 65,
	Space: 66,
	NonConvert: 67,
	LeftThumbMiddle: 68,
	LeftThumbLower: 69,
	RightThumbUpperInner: 70,
	RightThumbUpperOuter: 71,
	RightThumbMiddle: 72,
	KanaMode: 73,
	Convert: 74,
	RightThumbOuter: 75
};
/** The primary KLAnext's ErgoDox QWERTY gives each key without a character. */
const ERGODOX_SPECIALS = {
	14: -95,
	28: 8,
	39: 13,
	40: 16,
	53: -16,
	54: -18,
	64: 20,
	67: 8,
	70: 18,
	71: 27,
	74: 9,
	75: 13
};

/** Every ErgoDox index → the code written there. */
function ergodoxCodes() {
	const codeAt = { ...F.KLA_KEYS.ergodox };
	for (const [code, index] of Object.entries(THUMB_INDEX)) codeAt[index] = code;
	return codeAt;
}

function ergodox() {
	const codeAt = ergodoxCodes();
	// A thumb key alone sends the layout to the ErgoDox board, whatever the fingering.
	const empty = F.toKla(layout({ LeftThumbUpperInner: [null, null, null, null] }), {});
	same([empty.label, empty.author, empty.keyboardType], ['k', '', 'ergodox']);
	same(empty.fingerStart, {
		1: 29,
		2: 30,
		3: 31,
		4: 32,
		5: 66,
		6: 74,
		7: 35,
		8: 36,
		9: 37,
		10: 38
	});
	assert.equal(empty.keys.length, 76);
	empty.keys.forEach((key, id) => {
		same(
			key,
			{
				id,
				primary: ERGODOX_SPECIALS[id] ?? -1,
				shift: -1,
				altGr: -1,
				shiftAltGr: -1,
				finger: KLA_FINGER[DATA.boards.ergodox.fingers[codeAt[id]]]
			},
			`key ${id}`
		);
	});
}

function ergodoxCells() {
	// A character the key cannot take clears its special primary; a code of no
	// ErgoDox key, AltRight included, is left out.
	const rows = {
		NonConvert: ['ab', { dead: 'd' }, null, 'z'],
		LeftThumbUpperOuter: ['t', null, null, null],
		IntlRo: ['r', null, null, null],
		AltRight: ['x', null, null, null]
	};
	const out = F.toKla(layout(rows, { name: 'Dox' }), FINGERING);
	assert.equal(out.label, 'Dox');
	same(
		FIELDS.map((field) => out.keys[67][field]),
		[-1, -1, -1, cp('z')]
	);
	same(
		FIELDS.map((field) => out.keys[64][field]),
		[cp('t'), -1, -1, -1]
	);
	assert.equal(out.keys[75].primary, 13, 'AltRight is not written');
	assert.ok(out.keys.every((key) => key.primary !== cp('x') && key.primary !== cp('r')));
}

/** Each code is written on its own index. */
function ergodoxIndexes() {
	const codeAt = ergodoxCodes();
	for (const [id, code] of Object.entries(codeAt)) {
		if (code === 'Space' && Number(id) !== 66) continue;
		const written = F.toKla(
			layout({ LeftThumbUpperInner: [null, null, null, null], [code]: ['§', null, null, null] }),
			FINGERING
		);
		const at = written.keys.filter((key) => key.primary === cp('§')).map((key) => key.id);
		same(at, [Number(id)], `${code} at ${id}`);
	}
}

module.exports = async () => {
	european();
	ergodox();
	ergodoxCells();
	ergodoxIndexes();
};
