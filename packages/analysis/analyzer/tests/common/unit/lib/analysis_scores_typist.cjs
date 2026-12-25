// packages/analysis/analyzer/tests/common/unit/lib/analysis_scores_typist.cjs

/**
 * ==============================================================================
 * MODULE: Brute-Force KLA Typist
 * DESCRIPTION:
 * An oracle for KLA, SteveP's fork and KLAnext, written from the scorers'
 * documentation: it types a text one character at a time on a hand-written
 * fingering and sums each scorer's parts from what its fingers did.
 *
 * FEATURES & RATIONALE:
 * 1. Independent of the scorers: they sum over bigrams, this walks the text.
 * 2. Only the key centres and widths come from the data, being measurements.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis } = require('./layout_analysis_modules.cjs');

const { engine, scores, data } = loadAnalysis();

// ===============================
// ======= 1/ The keyboard =======
// ===============================

const FINGERS = ['lp', 'lr', 'lm', 'li', 'lt', 'rt', 'ri', 'rm', 'rr', 'rp'];
const PINKIES = ['lp', 'rp'];
const THUMBS = ['lt', 'rt'];
// Standard touch typing, written out key by key.
const KEYS_OF_FINGER = {
	lp: ['Backquote', 'Digit1', 'Tab', 'KeyQ', 'KeyA', 'KeyZ', 'ShiftLeft', 'IntlBackslash'],
	lr: ['Digit2', 'KeyW', 'KeyS', 'KeyX'],
	lm: ['Digit3', 'KeyE', 'KeyD', 'KeyC'],
	li: ['Digit4', 'Digit5', 'KeyR', 'KeyT', 'KeyF', 'KeyG', 'KeyV', 'KeyB'],
	lt: ['Space'],
	rt: ['AltRight'],
	ri: ['Digit6', 'Digit7', 'KeyY', 'KeyU', 'KeyH', 'KeyJ', 'KeyN', 'KeyM'],
	rm: ['Digit8', 'KeyI', 'KeyK', 'Comma'],
	rr: ['Digit9', 'KeyO', 'KeyL', 'Period'],
	rp: ['Digit0', 'KeyP', 'Semicolon', 'Quote', 'Slash', 'Enter', 'ShiftRight']
};
const FINGER_OF = {};
for (const [finger, codes] of Object.entries(KEYS_OF_FINGER))
	for (const code of codes) FINGER_OF[code] = finger;
const HOME = {
	lp: 'KeyA',
	lr: 'KeyS',
	lm: 'KeyD',
	li: 'KeyF',
	lt: 'Space',
	rt: 'Space',
	ri: 'KeyJ',
	rm: 'KeyK',
	rr: 'KeyL',
	rp: 'Semicolon'
};

// Base and Shift cells of the test layout, then the AltGr ones.
const BASE = {
	Backquote: ['`', '~'],
	Digit1: ['1', '!'],
	Digit3: ['3', '#'],
	Digit5: ['5', '%'],
	Digit8: ['8', '*'],
	Digit0: ['0', ')'],
	KeyQ: ['q', 'Q'],
	KeyW: ['w', 'W'],
	KeyE: ['e', 'E'],
	KeyR: ['r', 'R'],
	KeyT: ['t', 'T'],
	KeyY: ['y', 'Y'],
	KeyU: ['u', 'U'],
	KeyI: ['i', 'I'],
	KeyO: ['o', 'O'],
	KeyP: ['p', 'P'],
	KeyA: ['a', 'A'],
	KeyS: ['s', 'S'],
	KeyD: ['d', 'D'],
	KeyF: ['f', 'F'],
	KeyG: ['g', 'G'],
	KeyH: ['h', 'H'],
	KeyJ: ['j', 'J'],
	KeyK: ['k', 'K'],
	KeyL: ['l', 'L'],
	Semicolon: [';', ':'],
	Quote: ["'", '"'],
	KeyZ: ['z', 'Z'],
	KeyX: ['x', 'X'],
	KeyC: ['c', 'C'],
	KeyV: ['v', 'V'],
	KeyB: ['b', 'B'],
	KeyN: ['n', 'N'],
	KeyM: ['m', 'M'],
	Comma: [',', '<'],
	Period: ['.', '>'],
	Slash: ['/', '?'],
	Space: [' ', null]
};
// AltGr and Shift+AltGr cells.
const UPPER = { KeyE: ['€', '¢'], KeyP: ['¶', '§'], KeyQ: ['@', null], Space: ['_', null] };

const ROWS = {};
for (const [code, cells] of Object.entries(BASE))
	ROWS[code] = cells.concat(UPPER[code] || [null, null]);
const LAYOUT = { id: 'kla_test', rows: ROWS };

/** The keys and modifiers of each character of a set of rows. */
function strokesOf(rows, fingerOf) {
	const strokes = new Map([
		['\n', { code: 'Enter' }],
		['\t', { code: 'Tab' }]
	]);
	for (const [code, cells] of Object.entries(rows))
		cells.forEach((char, level) => {
			if (char === null) return;
			const left = FINGERS.indexOf(fingerOf[code]) <= FINGERS.indexOf('lt');
			strokes.set(char, {
				code,
				// The Shift of the other hand.
				shift: level % 2 === 1 ? (left ? 'ShiftRight' : 'ShiftLeft') : undefined,
				altgr: level >= 2 ? 'AltRight' : undefined
			});
		});
	return strokes;
}

// ====================================
// ======= 2/ The typist oracle =======
// ====================================

/**
 * Types a text: before each character the fingers it does not use go home, a
 * released modifier becomes the previous press, then the modifiers that go
 * down and the key are pressed. Characters without a key are skipped.
 * @returns {object} Counters, per finger and per hand.
 */
function typeText(text, { strokes, fingerOf, move }) {
	const zero = () => Object.fromEntries(FINGERS.map((f) => [f, 0]));
	const counters = {
		presses: 0,
		distance: zero(),
		usage: zero(),
		sameFinger: zero(),
		sameFingerNoRepeat: 0,
		sameHandNoRepeat: 0,
		leftAfterLeft: 0,
		rightAfterRight: 0
	};
	const at = { ...HOME };
	const goHome = (finger) => {
		counters.distance[finger] += move(finger, at[finger], HOME[finger], false);
		at[finger] = HOME[finger];
	};
	const hand = (finger) => (FINGERS.indexOf(finger) <= FINGERS.indexOf('lt') ? 'L' : 'R');
	let previous = null;
	let held = {};
	const press = (code) => {
		const finger = fingerOf[code];
		counters.distance[finger] += move(finger, at[finger], code, true);
		at[finger] = code;
		counters.usage[finger] += 1;
		counters.presses += 1;
		if (previous) {
			const before = fingerOf[previous];
			if (before === finger) {
				counters.sameFinger[finger] += 1;
				if (previous !== code) counters.sameFingerNoRepeat += 1;
			}
			if (hand(before) === hand(finger)) {
				if (hand(finger) === 'L') counters.leftAfterLeft += 1;
				else counters.rightAfterRight += 1;
				// Thumbs are no hand, so they count in neither hand's share.
				if (!THUMBS.includes(before) && !THUMBS.includes(finger) && previous !== code)
					counters.sameHandNoRepeat += 1;
			}
		}
		previous = code;
	};
	for (const char of text) {
		const stroke = strokes.get(char);
		if (!stroke) continue;
		const used = [stroke.code, stroke.shift, stroke.altgr].filter(Boolean).map((c) => fingerOf[c]);
		for (const finger of FINGERS) if (!used.includes(finger)) goHome(finger);
		for (const mod of ['shift', 'altgr']) {
			if (held[mod] && held[mod] !== stroke[mod]) previous = held[mod];
			if (stroke[mod] && stroke[mod] !== held[mod]) press(stroke[mod]);
		}
		press(stroke.code);
		held = stroke;
	}
	for (const finger of FINGERS) goHome(finger);
	return counters;
}

const centres = (form) => data.analysers.kla.model.geometry[form];
const stevepCentres = data.analysers.kla_stevep.model.geometry.european;

/** Straight line between key centres, in KLA's pixels. */
const euclid = (geometry) => (finger, from, to) =>
	Math.hypot(geometry[to][0] - geometry[from][0], geometry[to][1] - geometry[from][1]);

// SteveP's factors as the documentation gives them.
const KEY_PX = 50;
const TURN = (10 * Math.PI) / 180;
const LATERAL = 2;
const VERTICAL = { lp: 1.6, lr: 1.3, lm: 1.1, li: 1, ri: 1, rm: 1.1, rr: 1.3, rp: 1.6 };
const THUMB_FACTOR = 1.25;

/** SteveP's Fitts-style penalty of one move. */
function fitts(finger, from, to, pressing) {
	if (from === to) return 0;
	// A press is measured on the target's size, a return on the key left.
	const sized = pressing ? to : from;
	const other = pressing ? from : to;
	let x = (stevepCentres[sized][0] - stevepCentres[other][0]) / KEY_PX;
	let y = (stevepCentres[sized][1] - stevepCentres[other][1]) / KEY_PX;
	if (!THUMBS.includes(finger)) {
		// Turned 10 degrees toward its own hand: the two hands turn opposite ways.
		const angle = FINGERS.indexOf(finger) < FINGERS.indexOf('lt') ? -TURN : TURN;
		[x, y] = [x * Math.cos(angle) - y * Math.sin(angle), x * Math.sin(angle) + y * Math.cos(angle)];
	}
	const lx = Math.log2(1 + Math.abs(x) / (stevepCentres[sized][2] / KEY_PX));
	const ly = Math.log2(1 + Math.abs(y));
	return THUMBS.includes(finger)
		? THUMB_FACTOR * Math.hypot(lx, ly)
		: Math.hypot(LATERAL * lx, VERTICAL[finger] * ly);
}

// ======================================
// ======= 3/ The documented sums =======
// ======================================

const total = (perFinger) => FINGERS.reduce((sum, f) => sum + perFinger[f], 0);
const share = (part, whole) => (whole > 0 ? (100 * part) / whole : 0);
const CM_PER_PX = 1.9 / 50;

/** KLA's score and parts from the typist's counters. */
function klaExpected(c) {
	const n = c.presses;
	const cm = n > 0 ? (total(c.distance) * CM_PER_PX) / n : 0;
	const weights = { lp: 0.5, lr: 1, lm: 4, li: 2, lt: 0.5, rt: 0.5, ri: 2, rm: 4, rr: 1, rp: 0.5 };
	const distS = Math.max(0, 4 - cm) / 4;
	const fingerS =
		FINGERS.reduce((sum, f) => sum + Math.min(share(c.usage[f], n), 20) * weights[f], 0) / 260;
	const sf = share(c.sameFingerNoRepeat, n);
	const sh = share(c.sameHandNoRepeat, n);
	const sfS = Math.max(0, 10 - sf) / 10;
	const shS = Math.max(0, 50 - sh) / 50;
	return {
		value: 17 * shS + 17 * sfS + 33 * fingerS + 33 * distS,
		presses: n,
		parts: {
			distance_cm_per_press: cm,
			same_finger_pct: sf,
			same_hand_pct: sh,
			distance_score: 100 * distS,
			finger_score: 100 * fingerS,
			same_finger_score: 100 * sfS,
			same_hand_score: 100 * shS
		}
	};
}

/** The fork's score and parts from the typist's counters. */
function stevepExpected(c) {
	const n = c.presses;
	const weights = {
		lp: 1.6,
		lr: 1.3,
		lm: 1.1,
		li: 1,
		lt: 1,
		rt: 1,
		ri: 1,
		rm: 1.1,
		rr: 1.3,
		rp: 1.6
	};
	const penalty = n > 0 ? total(c.distance) / n : 0;
	const usage = n > 0 ? FINGERS.reduce((s, f) => s + c.usage[f] * weights[f], 0) / n : 0;
	const mirror = (f) => FINGERS[9 - FINGERS.indexOf(f)];
	const imbalance =
		n > 0
			? FINGERS.filter((f) => !THUMBS.includes(f)).reduce(
					(s, f) => s + (Math.max(0, c.usage[f] - c.usage[mirror(f)]) / 2) * weights[f],
					0
				) / n
			: 0;
	const distS = (100 * Math.max(0, 3 - penalty)) / 3;
	const fingerS = 100 * Math.max(0, 3 - 2 * (usage + imbalance));
	const sf = share(c.sameFingerNoRepeat, n);
	const sfS = 10 * Math.max(0, 10 - sf);
	return {
		value: 0.5 * distS + 0.2 * fingerS + 0.3 * sfS,
		presses: n,
		parts: {
			distance_penalty_per_press: penalty,
			same_finger_pct: sf,
			distance_score: distS,
			finger_score: fingerS,
			same_finger_score: sfS
		}
	};
}

/** KLAnext's score and parts, over the N characters of the text. */
function klanextExpected(c, characters) {
	const weights = {
		lp: 3.67,
		lr: 2.9,
		lm: 2,
		li: 1.85,
		lt: 1,
		rt: 1,
		ri: 1.85,
		rm: 2,
		rr: 2.9,
		rp: 3.67
	};
	const left = 1.1;
	const weight = (f) => weights[f] * (FINGERS.indexOf(f) <= FINGERS.indexOf('lt') ? left : 1);
	// 0.8 cm per press, at 50 px for 1.9 cm.
	const overhead = 0.8 / CM_PER_PX;
	const per = (v) => (characters > 0 ? v / characters : 0);
	const parts = {
		distance:
			0.44 *
			per(FINGERS.reduce((s, f) => s + weight(f) * (c.distance[f] + overhead * c.usage[f]), 0)),
		same_finger: 492 * per(FINGERS.reduce((s, f) => s + weight(f) * c.sameFinger[f], 0)),
		same_hand: 68.2 * per(left * c.leftAfterLeft + c.rightAfterRight) ** 2
	};
	return {
		value: parts.distance + parts.same_finger + parts.same_hand,
		presses: c.presses,
		parts
	};
}

/** Every number of a result against the expected one. */
function near(result, expected, label) {
	const close = (a, b, what) =>
		assert.ok(
			Math.abs(a - b) <= 1e-6 * Math.max(1, Math.abs(b)),
			`${label} ${what}: ${a} is not ${b}`
		);
	close(result.value, expected.value, 'value');
	close(result.presses, expected.presses, 'presses');
	assert.deepStrictEqual(Object.keys(result.parts).sort(), Object.keys(expected.parts).sort());
	for (const [part, value] of Object.entries(expected.parts))
		close(result.parts[part], value, part);
}

const STANDARD = { strokes: strokesOf(ROWS, FINGER_OF), fingerOf: FINGER_OF };

/** The typist's three results for a text on the test layout (ISO). */
function expectedFor(text, typist = STANDARD, geometry = centres('european')) {
	const kla = typeText(text, { ...typist, move: euclid(geometry) });
	const stevep = typeText(text, { ...typist, move: fitts });
	// KLAnext counts every character, typed or not.
	return {
		kla: klaExpected(kla),
		kla_stevep: stevepExpected(stevep),
		klanext: klanextExpected(kla, Array.from(text).length)
	};
}

module.exports = {
	STANDARD,
	FINGERS,
	FINGER_OF,
	ROWS,
	LAYOUT,
	CM_PER_PX,
	strokesOf,
	typeText,
	centres,
	euclid,
	klaExpected,
	klanextExpected,
	expectedFor,
	near,
	engine,
	scores
};
