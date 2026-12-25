// packages/analysis/analyzer/tests/common/unit/analysers/triples.test.cjs

/**
 * ==============================================================================
 * MODULE: Finger-Triple Statistics Of a200 And cmini
 * DESCRIPTION:
 * Every one of the thousand finger triples, typed by distinct characters on a
 * finger model that gives each finger three keys, must fall in the class the
 * definitions of the scorer documentation give it; the other parts are counted
 * by hand on small tables.
 *
 * WHAT IS CHECKED:
 * 1. a200's and cmini's trigram classes over all finger triples.
 * 2. a200's average of the two space thumbs, finger, hand and row use.
 * 3. cmini's word-only, case-folded, base-layer n-grams and hand use.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('analysers: triples');
const { scores } = loadAnalysis();

/** A share in percent, within a double's rounding. */
function near(actual, expected, what) {
	assert.ok(Math.abs(actual - expected) < 1e-9, `${what}: ${actual} is not ${expected}`);
}

// ================================
// ======= 1/ All triples =========
// ================================

const FINGERS = ['lp', 'lr', 'lm', 'li', 'lt', 'rt', 'ri', 'rm', 'rr', 'rp'];
// Three keys per finger; the thumbs borrow the middle columns.
const KEYS = {
	lp: ['KeyA', 'KeyQ', 'KeyZ'],
	lr: ['KeyS', 'KeyW', 'KeyX'],
	lm: ['KeyD', 'KeyE', 'KeyC'],
	li: ['KeyF', 'KeyR', 'KeyV'],
	lt: ['KeyG', 'KeyT', 'KeyB'],
	rt: ['KeyH', 'KeyY', 'KeyN'],
	ri: ['KeyJ', 'KeyU', 'KeyM'],
	rm: ['KeyK', 'KeyI', 'Comma'],
	rr: ['KeyL', 'KeyO', 'Period'],
	rp: ['Semicolon', 'KeyP', 'Slash']
};
const LETTERS = Array.from('αβγδεζηθικλμνξοπρστυφχψωϐϑϒϕϖϗ').map((c) => c.toLowerCase());
assert.equal(new Set(LETTERS).size, 30);

const profile = { fingers: {} };
const rows = {};
const charOf = {};
FINGERS.forEach((finger, f) => {
	charOf[finger] = KEYS[finger].map((code, i) => {
		profile.fingers[code] = finger;
		const char = LETTERS[f * 3 + i];
		rows[code] = [char, null, null, null];
		return char;
	});
});
const TRIPLE_LAYOUT = { id: 'triples', rows };

const hand = (f) => (FINGERS.indexOf(f) <= FINGERS.indexOf('lt') ? 'L' : 'R');
// Steps from the pinky toward the thumb: pinky 0, ring 1, middle 2, index 3, thumb 4.
const inwards = (f) => ['p', 'r', 'm', 'i', 't'].indexOf(f[1]);
const rising = (a, b, c) => a < b && b < c;

/** a200's class of a finger triple, from the documented classes. */
function a200Class([x, y, z]) {
	if (x === y && y === z) return 'sft';
	if (x === z) return hand(x) === hand(y) ? 'dsfb_red' : 'dsfb_alt';
	if (x === y || y === z) return 'sfb';
	const [hx, hy, hz] = [x, y, z].map(hand);
	if (hx === hz && hx !== hy) return 'alternate';
	const [a, b, c] = [x, y, z].map(inwards);
	if (hx === hy && hy === hz) {
		if (rising(a, b, c)) return 'oneh_in';
		return rising(c, b, a) ? 'oneh_out' : 'redirect';
	}
	return (hx === hy ? a < b : b < c) ? 'roll_in' : 'roll_out';
}

// The names cmini gives a200's classes; its split of the redirects apart.
const CMINI_NAMES = {
	sfb: 'sfb_trigram',
	dsfb_red: 'sfs_red',
	dsfb_alt: 'sfs_alt',
	oneh_in: 'onehand_in',
	oneh_out: 'onehand_out'
};

/** cmini's class of a finger triple: a200's, its redirects split by the index. */
function cminiClass(triple) {
	const name = a200Class(triple);
	if (name === 'redirect' && !triple.some((f) => f[1] === 'i')) return 'redirect_bad';
	return CMINI_NAMES[name] || name;
}

/** The trigram table of every finger triple of each class. */
function tablesByClass(classOf) {
	const tables = new Map();
	for (const x of FINGERS)
		for (const y of FINGERS)
			for (const z of FINGERS) {
				const name = classOf([x, y, z]);
				if (!tables.has(name)) tables.set(name, { chars: {}, bigrams: {}, trigrams: {} });
				tables.get(name).trigrams[charOf[x][0] + charOf[y][1] + charOf[z][2]] = 1;
			}
	return tables;
}

for (const [id, classOf, classes] of [
	['a200', a200Class, 10],
	['cmini', cminiClass, 11]
]) {
	const tables = tablesByClass(classOf);
	check(`${id}: every class has triples`, () => assert.equal(tables.size, classes));
	for (const [name, table] of tables)
		check(`${id} puts every ${name} triple in ${name}`, () => {
			const { parts } = scores.score(id, TRIPLE_LAYOUT, table, {
				profile,
				fingering: 'custom'
			});
			near(parts[name], 100, name);
		});
}

// ===============================
// ======= 2/ a200 by hand =======
// ===============================

const USE_LAYOUT = {
	id: 'use',
	rows: {
		Digit1: ['1', '!', null, null],
		KeyQ: ['q', 'Q', null, null],
		KeyS: ['s', 'S', null, null],
		KeyE: ['e', 'E', null, null],
		KeyF: ['f', 'F', null, null],
		KeyZ: ['z', 'Z', null, null],
		KeyJ: ['j', 'J', null, null],
		KeyI: ['i', 'I', null, null],
		KeyL: ['l', 'L', null, null],
		KeyP: ['p', 'P', null, null],
		AltRight: ['x', null, 'w', null]
	}
};
const tri = (trigrams, chars = {}) => ({ chars, bigrams: {}, trigrams });
const A200_PARTS = [
	...['alternate', 'roll_in', 'roll_out', 'oneh_in', 'oneh_out', 'redirect', 'sfb'],
	...['dsfb_red', 'dsfb_alt', 'sft', 'sfr', 'unknown', 'roll', 'onehand', 'dsfb'],
	...['roll_ratio', 'onehand_ratio', 'thumb', 'left_hand', 'right_hand'],
	...['lp', 'lr', 'lm', 'li', 'ri', 'rm', 'rr', 'rp'].map((f) => `finger_${f}`),
	...['row_top', 'row_home', 'row_bottom']
].sort();

check('a200 averages the space on either thumb, ratios included', () => {
	// « f j » rolls in with a left space (index to thumb) and out with a right
	// one; the other trigrams keep their class. « w » is on AltGr, unread.
	const table = tri({
		'f j': 1,
		sfj: 2,
		fsj: 4,
		sef: 3,
		fes: 5,
		sfe: 8,
		fée: 1,
		éfe: 2,
		feé: 3,
		ffj: 7,
		jff: 1,
		fjf: 2,
		fwe: 1
	});
	const result = scores.score('a200', USE_LAYOUT, table);
	assert.equal(result.value, null);
	assert.deepStrictEqual(Object.keys(result.parts).sort(), A200_PARTS);
	// 40 trigrams: unknown 1+2+3+1, repeated character 7+1+2.
	const of40 = (n) => (100 * n) / 40;
	near(result.parts.unknown, of40(7), 'unknown');
	near(result.parts.sfr, of40(10), 'sfr');
	near(result.parts.roll_in, of40(2.5), 'roll in');
	near(result.parts.roll_out, of40(4.5), 'roll out');
	near(result.parts.roll, of40(7), 'roll');
	near(result.parts.oneh_in, of40(3), 'onehand in');
	near(result.parts.oneh_out, of40(5), 'onehand out');
	near(result.parts.onehand, of40(8), 'onehand');
	near(result.parts.redirect, of40(8), 'redirect');
	near(result.parts.roll_ratio, (3 / 4 + 2 / 5) / 2, 'roll ratio');
	near(result.parts.onehand_ratio, 3 / 5, 'onehand ratio');
});

check('a200 adds both dsfb kinds', () => {
	// Index, ring, index on one hand; index, right index finger, index across.
	const rowsWithR = { ...USE_LAYOUT.rows, KeyR: ['r', null, null, null] };
	const layout = { id: 'dsfb', rows: rowsWithR };
	const { parts } = scores.score('a200', layout, tri({ fsr: 1, fjr: 3 }));
	near(parts.dsfb_red, 25, 'red');
	near(parts.dsfb_alt, 75, 'alt');
	near(parts.dsfb, 100, 'dsfb');
});

check('a200 has no ratio when a run has nothing outward', () => {
	// A left space makes it roll in only, a right one roll out only.
	const { parts } = scores.score('a200', USE_LAYOUT, tri({ 'f j': 1 }));
	assert.equal(parts.roll_ratio, null);
	assert.equal(parts.onehand_ratio, null);
	const empty = scores.score('a200', USE_LAYOUT, tri({})).parts;
	assert.equal(empty.roll_ratio, null);
	assert.equal(empty.sfr, 0);
	assert.equal(empty.row_top, 0);
	assert.equal(empty.thumb, 0);
});

check('a200 counts finger, hand and row use, the space on a thumb', () => {
	const chars = {
		q: 1,
		s: 2,
		e: 3,
		f: 5,
		j: 7,
		i: 11,
		l: 13,
		p: 17,
		z: 19,
		x: 23,
		' ': 29,
		1: 31,
		é: 37
	};
	const { parts } = scores.score('a200', USE_LAYOUT, { chars, bigrams: {} });
	// Typed: 1+2+3+5+7+11+13+17+19+31 on fingers, 23 on the right thumb key
	// and 29 spaces; é has no key.
	const all = 161;
	const uses = { lp: 51, lr: 2, lm: 3, li: 5, ri: 7, rm: 11, rr: 13, rp: 17 };
	for (const [finger, n] of Object.entries(uses))
		near(parts[`finger_${finger}`], (100 * n) / all, finger);
	// A key outside the three rows adds no row share.
	assert.deepStrictEqual(Object.keys(parts).sort(), A200_PARTS);
	near(parts.thumb, (100 * 29) / all, 'thumb');
	near(parts.left_hand, (100 * 61) / all, 'left hand');
	near(parts.right_hand, (100 * 48) / all, 'right hand');
	// Top q e i p, home s f j l, bottom z; the number row and the thumb none.
	near(parts.row_top, (100 * 32) / 78, 'top');
	near(parts.row_home, (100 * 27) / 78, 'home');
	near(parts.row_bottom, (100 * 19) / 78, 'bottom');
});

check('a200 reads the Shift layer, and the profile only in custom mode', () => {
	// Two shifted letters on one finger and a right one: a same-finger pair.
	const layout = { id: 'shift', rows: { ...USE_LAYOUT.rows, KeyR: ['r', 'R', null, null] } };
	const table = tri({ FRj: 1 });
	near(scores.score('a200', layout, table).parts.sfb, 100, 'official');
	const moved = { fingers: { KeyR: 'lm' } };
	near(scores.score('a200', layout, table, { profile: moved }).parts.sfb, 100, 'profile unused');
	near(
		scores.score('a200', layout, table, { profile: moved, fingering: 'custom' }).parts.sfb,
		0,
		'custom'
	);
});

// ================================
// ======= 3/ cmini by hand =======
// ================================

const CMINI_LAYOUT = {
	id: 'cmini',
	rows: {
		KeyF: ['f', '!', null, null],
		KeyR: ['r', 'R', null, null],
		KeyS: ['s', 'S', null, null],
		KeyJ: ['j', 'J', null, null],
		Space: [' ', null, null, null]
	}
};

check('cmini counts same finger bigrams inside words, case folded', () => {
	const bigrams = {
		fr: 3,
		FR: 2,
		ff: 5,
		fF: 7,
		'f ': 11,
		' f': 13,
		'f\n': 17,
		fé: 19,
		éü: 23,
		fj: 29
	};
	const { parts, value } = scores.score('cmini', CMINI_LAYOUT, { chars: {}, bigrams });
	assert.equal(value, null);
	// 3+2 same finger of 3+2+5+7+19+23+29 = 88 bigrams without whitespace.
	near(parts.sfb, (100 * 5) / 88, 'sfb');
});

check('cmini sorts repeated, unknown and spaced trigrams', () => {
	const trigrams = {
		ffj: 1,
		jff: 2,
		fjF: 3,
		'é!j': 4,
		fés: 5,
		fsé: 6,
		'sf!': 7,
		' fj': 100,
		'f j': 100,
		'fj ': 100,
		fjr: 8,
		fsj: 9
	};
	const { parts } = scores.score('cmini', CMINI_LAYOUT, { chars: {}, bigrams: {}, trigrams });
	const of45 = (n) => (100 * n) / 45;
	near(parts.sfr, of45(6), 'repeated character');
	// « ! » is on the Shift layer, which cmini does not read.
	near(parts.unknown, of45(22), 'unknown');
	near(parts.sfs_alt, of45(8), 'index, right, index');
	near(parts.alternate, 0, 'alternate');
	near(parts.roll_in, 0, 'roll in');
	near(parts.roll_out, of45(9), 'index to ring, then right');
});

check('cmini sums rolls, one hands, redirects and skipgrams', () => {
	const rows = {
		KeyA: ['a'],
		KeyS: ['s'],
		KeyD: ['d'],
		KeyF: ['f'],
		KeyG: ['g'],
		KeyJ: ['j'],
		KeyK: ['k']
	};
	for (const row of Object.values(rows)) row.push(null, null, null);
	const trigrams = {
		sfj: 1,
		fsj: 2,
		asd: 3,
		dsa: 4,
		sfd: 5,
		asa: 6,
		ads: 7,
		fgd: 8,
		fjg: 9,
		fdg: 10
	};
	const { parts } = scores.score(
		'cmini',
		{ id: 'sums', rows },
		{ chars: {}, bigrams: {}, trigrams }
	);
	const share = (n) => (100 * n) / 55;
	near(parts.roll_in, share(1), 'roll in');
	near(parts.roll_out, share(2), 'roll out');
	near(parts.roll, share(3), 'roll');
	near(parts.onehand_in, share(3), 'onehand in');
	near(parts.onehand_out, share(4), 'onehand out');
	near(parts.onehand, share(7), 'onehand');
	near(parts.roll_total, share(10), 'roll total');
	near(parts.redirect, share(5), 'redirect');
	near(parts.redirect_bad, share(7), 'bad redirect');
	near(parts.redirect_total, share(12), 'redirect total');
	near(parts.sfr, share(6), 'repeated character');
	near(parts.sfb_trigram, share(8), 'same finger pair');
	near(parts.sfs_red, share(10), 'skipgram on one hand');
	near(parts.sfs_alt, share(9), 'skipgram across');
	near(parts.sfs, share(19), 'sfs');
});

check('cmini shares the hands among the typed characters but spaces', () => {
	const chars = { f: 1, F: 2, j: 5, ' ': 100, é: 7, '!': 9 };
	const { parts } = scores.score('cmini', CMINI_LAYOUT, { chars, bigrams: {} });
	near(parts.left_hand, 37.5, 'left');
	near(parts.right_hand, 62.5, 'right');
	const none = scores.score('cmini', CMINI_LAYOUT, { chars: {}, bigrams: {} }).parts;
	assert.equal(none.left_hand, 0);
	assert.equal(none.right_hand, 0);
	assert.equal(none.sfb, 0);
	assert.equal(none.alternate, 0);
});

check('a200 and cmini of one call keep their own layers', () => {
	const table = tri({ '!rj': 1 }, { '!': 1, j: 1 });
	const all = scores.scoreAll(CMINI_LAYOUT, table);
	near(all.cmini.official.parts.unknown, 100, 'cmini does not read Shift');
	near(all.a200.official.parts.sfb, 100, 'a200 does');
});
