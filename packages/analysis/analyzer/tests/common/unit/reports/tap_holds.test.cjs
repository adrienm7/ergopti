// packages/analysis/analyzer/tests/common/unit/reports/tap_holds.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Tap-Hold Gate
 * DESCRIPTION:
 * tapHoldKeys() lists a layout's tap-hold keys and tapHoldReport() how a corpus
 * uses each: taps, holds, taps rolled into a key of the same hand, holds typing
 * on the hold's own hand.
 *
 * WHAT IS CHECKED:
 * 1. The tap-hold keys of a layout and the modifiers each holds.
 * 2. Every count of the report, worked by hand on a corpus.
 * 3. Keys the board lacks, layouts without tap-holds, options.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const { engine } = loadAnalysis();
const check = createChecks('reports: tap_holds');

// =============================
// ======= 1/ Fixture ==========
// =============================

// « nav » is held by F for the left hand (its own hand) and D for the right.
// « sym » is held by J for both; its other tap keys never come first.
const LEVELS = [
	{ id: 'base' },
	{ id: 'shift', shift: true },
	{ id: 'nav', hold: ['nav'] },
	{ id: 'shift_nav', hold: ['nav'], shift: true },
	{ id: 'sym', hold: ['sym'] }
];

const row = (base, nav = null, sym = null) => [base, null, nav, null, sym];

const LAYOUT = {
	id: 'taps',
	rows: {
		KeyF: row('f'),
		KeyD: row('d'),
		KeyJ: row('j'),
		KeyA: row('a', '1'),
		KeyU: row('u', '2'),
		KeyK: row('k', null, '3'),
		KeyS: row('s', null, '4'),
		KeyE: row('e', { dead: 'sup' })
	},
	dead: { sup: { 1: '¹', 4: '⁴', u: 'ú' } },
	levels: LEVELS,
	modifiers: {
		nav: {
			label: 'Nav',
			for_left_hand: ['KeyF'],
			for_right_hand: ['KeyD'],
			tap_keys: ['KeyF', 'KeyD']
		},
		sym: {
			label: 'Sym',
			for_left_hand: ['KeyJ', 'KeyF', 'IntlBackslash'],
			for_right_hand: ['KeyJ'],
			tap_keys: ['KeyJ', 'KeyF', 'IntlBackslash']
		}
	}
};

const CORPUS = {
	chars: { f: 4, a: 1, k: 1, s: 1, d: 2, j: 1, 1: 3, 2: 2, 3: 1, 4: 5, '¹': 2, '⁴': 1, ú: 1 },
	// f>a: F rolls into its own hand. f>j: other hand. ff: the same key.
	bigrams: { fa: 3, fj: 2, ff: 1, df: 2, jk: 1, dk: 1, ak: 7 }
};

// ====================================
// ======= 2/ Keys and report =========
// ====================================

check('tap-hold keys: code to the modifiers it holds, in their order', () => {
	assert.deepEqual(Array.from(engine.tapHoldKeys(LAYOUT)), [
		['KeyF', ['nav', 'sym']],
		['KeyD', ['nav']],
		['KeyJ', ['sym']],
		['IntlBackslash', ['sym']]
	]);
	assert.equal(engine.tapHoldKeys({ id: 'plain', rows: {} }).size, 0);
	const noTaps = { modifiers: { m: { for_left_hand: ['KeyF'], for_right_hand: ['KeyF'] } } };
	assert.equal(engine.tapHoldKeys(noTaps).size, 0);
});

check('report: taps, holds and their risks per key', () => {
	const result = engine.tapHoldReport(LAYOUT, CORPUS, { keyboard: 'ansi' });
	// Holds: « 1 » (3), « ¹ » (2, one run of F for both its keys), « ⁴ » (F
	// then J) and « ú » (F) give F 7 and, with « 3 » (1) and « 4 » (5), J 7;
	// « 2 » (2) gives D 2. Presses: f4 a1 k1 s1 d2 j1 = 10 single, 1: 3x2,
	// 2: 2x2, 3: 1x2, 4: 5x2, ¹: 2x4, ⁴: 1x4, ú: 1x3.
	const presses = 10 + 6 + 4 + 2 + 10 + 8 + 4 + 3;
	assert.equal(result.presses, presses);
	assert.equal(result.holdShare, (100 * 16) / presses);
	// Board order; ANSI has no IntlBackslash.
	assert.deepEqual(result.keys, [
		{
			code: 'KeyD',
			holds: ['nav'],
			taps: 2,
			held: 2,
			holdShare: 50,
			rollAfterTap: 100,
			sameHandHold: 0
		},
		{
			code: 'KeyF',
			holds: ['nav', 'sym'],
			taps: 4,
			held: 7,
			holdShare: (100 * 7) / 11,
			rollAfterTap: 75,
			sameHandHold: 100
		},
		{
			code: 'KeyJ',
			holds: ['sym'],
			taps: 1,
			held: 7,
			holdShare: (100 * 7) / 8,
			rollAfterTap: 100,
			// Only « 3 » is typed on J's own hand.
			sameHandHold: (100 * 1) / 7
		}
	]);
});

check('report: a key never used shows zero shares', () => {
	const result = engine.tapHoldReport(LAYOUT, { chars: {}, bigrams: {} });
	assert.equal(result.presses, 0);
	assert.equal(result.holdShare, 0);
	assert.equal(result.keys.length, 4);
	const [first] = result.keys;
	assert.deepEqual(
		[first.taps, first.held, first.holdShare, first.rollAfterTap, first.sameHandHold],
		[0, 0, 0, 0, 0]
	);
});

check('report: a held non tap-hold modifier is no hold', () => {
	const layout = {
		id: 'caps',
		rows: { KeyF: row('f'), KeyA: row('a', '1') },
		levels: LEVELS.slice(0, 4).concat({ id: 'sym', hold: ['sym'] }),
		modifiers: {
			nav: { label: 'Nav', for_left_hand: ['CapsLock'], for_right_hand: ['CapsLock'] },
			sym: {
				label: 'Sym',
				for_left_hand: ['KeyJ'],
				for_right_hand: ['KeyJ'],
				tap_keys: ['KeyJ']
			}
		}
	};
	const result = engine.tapHoldReport(layout, { chars: { 1: 2, f: 1 }, bigrams: {} });
	assert.equal(result.holdShare, 0);
	// Two presses for each « 1 » (CapsLock and A), one for « f ».
	assert.equal(result.presses, 5);
	assert.deepEqual(
		result.keys.map((key) => [key.code, key.held]),
		[['KeyJ', 0]]
	);
});

check('report: a layout without a tap-hold key measures nothing', () => {
	const plain = { id: 'plain', rows: { KeyF: ['f', 'F', null, null] } };
	assert.deepEqual(engine.tapHoldReport(plain, { chars: { f: 3 }, bigrams: {} }), {
		keys: [],
		presses: 0,
		holdShare: 0
	});
});

check('report: the typing mode reaches the measure', () => {
	// « x » on F and J, both tap keys of the layout.
	const twice = {
		...LAYOUT,
		rows: { KeyR: row('r'), KeyF: row('x'), KeyJ: row('x') }
	};
	const taps = (typing) =>
		engine
			.tapHoldReport(twice, { chars: { r: 1, x: 1 }, bigrams: { rx: 1 } }, { typing })
			.keys.filter((key) => key.taps > 0)
			.map((key) => key.code);
	assert.deepEqual(taps('best'), ['KeyJ']);
	assert.deepEqual(taps('fixed'), ['KeyF']);
});
