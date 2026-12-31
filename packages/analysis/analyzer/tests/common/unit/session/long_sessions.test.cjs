// packages/analysis/analyzer/tests/common/unit/session/long_sessions.test.cjs

/**
 * ==============================================================================
 * MODULE: Long Score Sessions
 * DESCRIPTION:
 * A session marks what a trial already walked with the trial's stamp, and its
 * counters of stamps start over when the arrays that hold them are full. The
 * engine under test holds its stamps on one byte, so that a few hundred trials
 * pass that point several times, beside an engine that never reaches it.
 *
 * WHAT IS CHECKED:
 * 1. Every trial's total, whole or incremental, before and after the stamps
 *    start over, for characters of one way and of several.
 * 2. A session that made more distinct changes than the rule graph keeps.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { CODE_OF, QWERTY, aloneWith, assertNear } = require('../lib/analysis_session_oracle.cjs');
const { copyRows, seeded } = require('../lib/analysis_session_oracle.cjs');

const check = createChecks('session: long_sessions');
// The built-ins of this realm, with one-byte stamps.
const SMALL_STAMPS = Object.create(globalThis, { Uint32Array: { value: Uint8Array } });
const { engine } = loadAnalysis();
const { engine: small } = loadAnalysis({ globals: { globalThis: SMALL_STAMPS } });

// « q », « x » and « z » share no n-gram with the other letters: what they mark
// stays marked, until they move again.
const TEXT = 'the other hand\nand then that one\nqxz\nxq\nzqx';
const LETTERS = Array.from('etaonhdr');
const RARE = Array.from('qxz');
// A byte counts 255 stamps, or 254 where the last one is never given: the rare
// letters come back on the stamp they had, and on its neighbors.
const PERIODS = [253, 254, 255, 256];
const CYCLES = 3;
const COMMIT_EVERY = 50;

/** A layout with the base cells of two keys exchanged, their other levels kept. */
function swapped(layout, one, other) {
	const rows = copyRows(layout.rows);
	[rows[one][0], rows[other][0]] = [rows[other][0], rows[one][0]];
	return { ...layout, rows };
}

/**
 * Tries the same moves in both engines, whose totals are the same.
 * @param {object} start - The first layout.
 * @param {number} seed - The moves' seed.
 * @param {number} period - The trials between two moves of the rare letters.
 * @returns {Set<string>} How the trials were walked.
 */
function bothTry(start, seed, period) {
	const ngrams = engine.ngramsFromText(TEXT);
	const sessions = [engine, small].map((each) => each.scoreSession(start, ngrams));
	const random = seeded(seed);
	const pick = (letters) => CODE_OF[letters[Math.floor(random() * letters.length)]];
	const walks = new Set();
	let current = start;
	for (let i = 1; i <= CYCLES * period; i++) {
		// A rare letter goes to the slash, which the text never types.
		const layout =
			i % period === 1
				? swapped(current, pick(RARE), CODE_OF['/'])
				: swapped(current, pick(LETTERS), pick(LETTERS));
		const [long, short] = sessions.map((session) => session.trial(layout));
		assert.equal(short.total, long.total, `trial ${i}`);
		assert.equal(short.walk, long.walk, `trial ${i}`);
		walks.add(short.walk);
		if (i % COMMIT_EVERY !== 0) continue;
		long.commit();
		short.commit();
		current = layout;
	}
	return walks;
}

check('one way each: the stamps start over without a trace', () => {
	for (const period of PERIODS)
		assert.deepEqual([...bothTry(QWERTY, 3, period)], ['stream'], `${period}`);
});

check('several ways: the stamps start over without a trace', () => {
	const rows = copyRows(QWERTY.rows);
	// « e », « t », « q » and « x » a second time, on AltGr.
	rows.KeyU[2] = 'e';
	rows.KeyG[2] = 't';
	rows.KeyI[2] = 'q';
	rows.KeyV[2] = 'x';
	for (const period of PERIODS)
		assert.deepEqual([...bothTry({ ...QWERTY, rows }, 5, period)], ['context'], `${period}`);
});

check('more distinct changes than are kept: each trial is still scored whole', () => {
	// The rule graph keeps 1024 sets of touched symbols: every pair of 48 cells is
	// 1128 of them. The accent dead key makes the graph; ê is typed through it.
	const codes = Object.values(CODE_OF);
	const rows = copyRows(QWERTY.rows);
	rows.BracketLeft = [{ dead: 'hat' }, null, null, null];
	const start = { ...QWERTY, rows, dead: { hat: { e: 'ê', a: 'â', ' ': '^' } } };
	const ngrams = engine.ngramsFromText('fête\nâme');
	const session = engine.scoreSession(start, ngrams);
	const alone = aloneWith(engine);
	const places = codes.flatMap((code) =>
		[0, 1].flatMap((level) => (rows[code][level] === null ? [] : [[code, level]]))
	);
	let tried = 0;
	for (let one = 0; one < places.length; one++)
		for (let other = one + 1; other < places.length; other++) {
			const [[from, level], [to, second]] = [places[one], places[other]];
			const moved = copyRows(rows);
			[moved[from][level], moved[to][second]] = [moved[to][second], moved[from][level]];
			const layout = { ...start, rows: moved };
			const trial = session.trial(layout);
			tried += 1;
			// The answers around and past the limit, each against a whole measure.
			if (tried % 97 === 0) assertNear(trial.total, alone(layout, ngrams), `change ${tried}`);
		}
	assert.ok(tried > 1024, `${tried} distinct changes`);
});
