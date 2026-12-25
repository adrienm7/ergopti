// packages/analysis/analyzer/tests/common/unit/lib/analysis_session_oracle.cjs

/**
 * ==============================================================================
 * MODULE: Score Session Oracle For Tests
 * DESCRIPTION:
 * What the score session and key report tests share: a layout's score measured
 * alone, which every trial must give, and the comparison of numbers and of
 * per-key values to rounding.
 *
 * FEATURES & RATIONALE:
 * 1. The oracle measures a layout from nothing: a session never answers for
 *    itself.
 * 2. Its reference costs points whatever the weights are: a total does not
 *    read the reference, but a score without one is refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

// Relative gap allowed between two orders of the same float sums.
const FLOAT_TOLERANCE = 1e-9;
// Enough for any weight on the unsupported characters to cost points.
const REFERENCE_UNSUPPORTED = 1000;
// A small linear congruential generator (Lehmer's, modulus 2^31 - 1).
const LEHMER_FACTOR = 48271;
const LEHMER_MODULUS = 2147483647;

/** A seeded generator of numbers in [0, 1). */
function seeded(seed) {
	let state = seed * LEHMER_FACTOR;
	return () => {
		state = (state * LEHMER_FACTOR) % LEHMER_MODULUS;
		return state / LEHMER_MODULUS;
	};
}

/** Asserts a number, to rounding. */
function assertNear(actual, expected, where) {
	assert.equal(typeof actual, 'number', where);
	const gap = FLOAT_TOLERANCE * Math.max(1, Math.abs(expected));
	assert.ok(Math.abs(actual - expected) <= gap, `${where}: ${actual}, expected ${expected}`);
}

/** Asserts code → number for every key; the keys not named are expected at 0. */
function assertPerKey(actual, expected, where) {
	for (const code of Object.keys(expected)) assert.ok(code in actual, `${where}: no ${code}`);
	for (const [code, value] of Object.entries(actual))
		assertNear(value, expected[code] || 0, `${where} ${code}`);
}

/**
 * The oracle of an engine: the total of a layout measured alone.
 * @param {object} engine - From loadAnalysis().
 * @returns {function(object, object, object=): number} (layout, ngrams, options) → total.
 */
function aloneWith(engine) {
	const reference = engine.libraryLayouts().find(({ id }) => id === engine.referenceLayout());
	const basis = engine.analyse(reference, engine.ngramsFromText('minimum decade')).referenceBasis;
	const metrics = { ...basis.metrics, unsupported: REFERENCE_UNSUPPORTED };
	const referenceBasis = { ...basis, metrics };
	return (layout, ngrams, options = {}) => {
		const result = { ...engine.measure(layout, ngrams, options), referenceBasis };
		return engine.score(result, options.weights, options.floors, options.grades).total;
	};
}

/** Each scored metric's weight at 0. */
const noWeights = (engine) =>
	Object.fromEntries(Object.keys(engine.defaultWeights()).map((id) => [id, 0]));

/** A tiny QWERTY's keys: its three letter rows, the letters also in upper case. */
const QWERTY_ROWS = [
	['KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft BracketRight', 'qwertyuiop[]'],
	['KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon', 'asdfghjkl;'],
	['KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash', 'zxcvbnm,./']
];
/** Character → its key on QWERTY. */
const CODE_OF = {};
const QWERTY = { id: 'qwerty', rows: { Space: [' ', null, null, null] } };
for (const [codes, characters] of QWERTY_ROWS)
	codes.split(' ').forEach((code, i) => {
		const upper = characters[i].toUpperCase();
		CODE_OF[characters[i]] = code;
		// A sign has no upper case: its second level would be a second way.
		QWERTY.rows[code] = [characters[i], upper === characters[i] ? null : upper, null, null];
	});

/** The filled places [code, level] of some keys of a layout. */
const filledPlaces = (rows, codes) =>
	codes.flatMap((code) =>
		rows[code].flatMap((cell, level) => (cell === null ? [] : [[code, level]]))
	);

/** A layout's rows, copied so that a test may write them. */
const copyRows = (rows) =>
	Object.fromEntries(Object.entries(rows).map(([code, row]) => [code, row.slice()]));

module.exports = {
	CODE_OF,
	QWERTY,
	aloneWith,
	assertNear,
	assertPerKey,
	copyRows,
	filledPlaces,
	noWeights,
	seeded
};
