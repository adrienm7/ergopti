// packages/analysis/analyzer/tests/common/unit/scoring/similarity.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Similarity And Optimizer Settings Test
 * DESCRIPTION:
 * layoutSimilarity() and similarityWeights() (layout-analysis.md, « API »), each
 * share worked by hand on a corpus of a few characters, and the optimizer's
 * settings the engine reads: substitutions(), changePenalty(), similarMarkGap().
 *
 * WHAT IS CHECKED:
 * 1. Same key, same finger and row, moved, missing and ignored characters.
 * 2. Boards: the keyboard, a fingering profile, the angle mod.
 * 3. Layouts sharing their rows with other dead-key tables.
 * 4. The settings, their copies and refusals.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { refusesAnalysis } = require('../lib/analysis_scoring_refusals.cjs');

const check = createChecks('scoring: similarity');
const { engine: E, data } = loadAnalysis({
	change(d) {
		d.model.substitutions = { '’': "'" };
	}
});

// ===========================
// ======= 1/ Helpers ========
// ===========================

const cells = (base = null, shift = null, altgr = null) => [base, shift, altgr, null];
const layout = (rows, more = {}) => ({ id: 't', rows, ...more });

/** « a » 6 times, « b » 3, « c » once, and spaces, which are left out. */
const CORPUS = E.prepareNgrams({ chars: { ' ': 50, a: 6, b: 3, c: 1 }, bigrams: {} });

/** The four shares as [weighted key, weighted finger, unweighted key, unweighted finger]. */
function shares(a, b, options, corpus = CORPUS) {
	const out = E.layoutSimilarity(layout(a), layout(b), corpus, options);
	return [
		out.weighted.sameKey,
		out.weighted.sameFingerRow,
		out.unweighted.sameKey,
		out.unweighted.sameFingerRow
	];
}

const BASE = { KeyF: cells('a'), KeyD: cells('b'), KeyS: cells('c') };

// ====================================
// ======= 2/ The measure =============
// ====================================

check('a layout and its copy are alike', () => {
	const out = E.layoutSimilarity(layout(BASE), layout({ ...BASE }), CORPUS);
	assert.deepStrictEqual(out, {
		weighted: { sameKey: 100, sameFingerRow: 100 },
		unweighted: { sameKey: 100, sameFingerRow: 100 },
		chars: 3,
		occurrences: 10
	});
});

check('a move to the other column of the index keeps the finger and row', () => {
	// « a » from F to G, both left index on the home row.
	const other = { KeyG: cells('a'), KeyD: cells('b'), KeyS: cells('c') };
	const [key, finger, keyAll, fingerAll] = shares(BASE, other);
	assert.equal(key, 40);
	assert.equal(finger, 100);
	assert.equal(keyAll, (100 * 2) / 3);
	assert.equal(fingerAll, 100);
});

check('another finger, row or level is another place', () => {
	const moves = {
		// Same row, another finger.
		finger: { KeyJ: cells('a'), KeyD: cells('b'), KeyS: cells('c') },
		// Same finger, another row.
		row: { KeyR: cells('a'), KeyD: cells('b'), KeyS: cells('c') },
		// The same key on another level.
		level: { KeyF: cells(null, 'a'), KeyD: cells('b'), KeyS: cells('c') }
	};
	for (const [name, moved] of Object.entries(moves))
		assert.deepStrictEqual(shares(BASE, moved), [40, 40, 200 / 3, 200 / 3], name);
});

check('a character only one layout types has moved, one neither types is left out', () => {
	const two = { KeyF: cells('a'), KeyD: cells('b') };
	const only = E.layoutSimilarity(layout(BASE), layout(two), CORPUS);
	assert.equal(only.chars, 3);
	assert.equal(only.weighted.sameKey, 90);
	assert.equal(only.weighted.sameFingerRow, 90);
	assert.deepStrictEqual(E.layoutSimilarity(layout(two), layout(BASE), CORPUS), only, 'symmetric');
	const neither = E.layoutSimilarity(layout(two), layout({ ...two }), CORPUS);
	assert.equal(neither.chars, 2);
	assert.equal(neither.occurrences, 9);
});

check('a corpus with nothing either layout types is refused', () => {
	const spaces = { chars: { ' ': 3 }, bigrams: {} };
	for (const corpus of [spaces, { chars: { z: 1 }, bigrams: {} }])
		refusesAnalysis(
			E,
			() => E.layoutSimilarity(layout(BASE), layout(BASE), corpus),
			'similarity_empty',
			{},
			'no corpus character to compare the layouts on'
		);
});

check('similarityWeights counts each character but the space', () => {
	assert.deepStrictEqual(
		[...E.similarityWeights(CORPUS)],
		[
			['a', 6],
			['b', 3],
			['c', 1]
		]
	);
});

// ====================================
// ======= 3/ Boards and dead keys ====
// ====================================

check('the chosen keyboard decides what is typed', () => {
	const extra = { ...BASE, IntlBackslash: cells('d') };
	const corpus = { chars: { a: 1, d: 1 }, bigrams: {} };
	const chars = (options) => E.layoutSimilarity(layout(extra), layout(BASE), corpus, options).chars;
	assert.equal(chars(), 2);
	assert.equal(chars({ keyboard: 'ansi' }), 1);
});

check('each layout is placed with its own fingering', () => {
	// Under angle mod the Z key is the ring finger's neighbour: the same key,
	// pressed by another finger, is still the same key.
	const rows = { KeyX: cells('a') };
	const corpus = { chars: { a: 1 }, bigrams: {} };
	const angle = layout({ KeyZ: cells('a') }, { fingering: 'angle' });
	// Angle mod types Z with the ring finger, as X is typed without it.
	const out = E.layoutSimilarity(angle, layout(rows), corpus);
	assert.equal(out.weighted.sameKey, 0);
	assert.equal(out.weighted.sameFingerRow, 100);
	// A profile fingering both keys alike does the same for a standard layout.
	const plain = layout({ KeyZ: cells('a') });
	assert.equal(E.layoutSimilarity(plain, layout(rows), corpus).weighted.sameFingerRow, 0);
	const profile = { fingers: { KeyZ: 'lr', KeyX: 'lr' } };
	assert.equal(
		E.layoutSimilarity(plain, layout(rows), corpus, { profile }).weighted.sameFingerRow,
		100
	);
});

check('the same rows with other dead keys are placed again', () => {
	const rows = { KeyD: cells({ dead: 'x' }), KeyF: cells('f'), KeyJ: cells('j') };
	const first = layout(rows, { dead: { x: { f: 'à' } } });
	const second = layout(rows, { dead: { x: { j: 'à' } } });
	const corpus = { chars: { à: 1 }, bigrams: {} };
	assert.equal(E.layoutSimilarity(first, first, corpus).weighted.sameKey, 100);
	assert.equal(E.layoutSimilarity(second, first, corpus).weighted.sameKey, 0);
	// And with a letter behind it, a layout moves when its dead key moves.
	const moved = layout({ ...rows, KeyD: cells(), KeyS: cells({ dead: 'x' }) }, first);
	moved.rows = { ...rows, KeyD: cells(), KeyS: cells({ dead: 'x' }) };
	assert.equal(E.layoutSimilarity(first, moved, corpus).weighted.sameKey, 0);
});

// ====================================
// ======= 4/ Optimizer settings ======
// ====================================

check('substitutions() is a copy of the model’s', () => {
	const copy = E.substitutions();
	assert.deepStrictEqual(copy, { '’': "'" });
	copy.x = 'y';
	assert.deepStrictEqual(data.model.substitutions, { '’': "'" });
});

/** Runs a check on a change penalty block of the data. */
function penalty(block, body) {
	const saved = data.change_penalty;
	data.change_penalty = block;
	try {
		body();
	} finally {
		data.change_penalty = saved;
	}
}

const BLOCK = {
	presets: { strong: 4, none: 0 },
	default_preset: 'none',
	default_limit: 0,
	max_weight: 4
};

check('changePenalty gives a copy of the settings, bounds included', () => {
	penalty(BLOCK, () => {
		const out = E.changePenalty();
		assert.deepStrictEqual(out, {
			presets: { strong: 4, none: 0 },
			defaultPreset: 'none',
			maxWeight: 4,
			defaultLimit: 0
		});
		assert.deepStrictEqual(Object.keys(out.presets), ['strong', 'none']);
		out.presets.strong = 1;
		assert.equal(BLOCK.presets.strong, 4);
	});
});

check('changePenalty refuses a broken block', () => {
	const cases = [
		[undefined, 'the data has no change_penalty'],
		[null, 'the data has no change_penalty'],
		['x', 'the data has no change_penalty'],
		...[0, -1, Infinity, NaN, '4'].map((max) => [
			{ ...BLOCK, max_weight: max },
			`change_penalty max_weight ${max} is not a number > 0`
		]),
		...[-1, 5, '1', NaN].map((weight) => [
			{ ...BLOCK, presets: { strong: weight, none: 0 } },
			'change_penalty preset strong is not in [0, 4]'
		]),
		...['other', 'toString'].map((id) => [
			{ ...BLOCK, default_preset: id },
			`change_penalty default ${id} is no preset`
		]),
		...[-1, 1.5, '1', undefined].map((limit) => [
			{ ...BLOCK, default_limit: limit },
			`change_penalty default_limit ${limit} is not an integer ≥ 0`
		])
	];
	for (const [block, what] of cases)
		penalty(block, () =>
			assert.throws(() => E.changePenalty(), { message: `layout_analysis: ${what}` })
		);
});

check('similarMarkGap is a finite number at 0 or more', () => {
	const saved = data.model.similar_mark_gap;
	for (const gap of [0, 0.56]) {
		data.model.similar_mark_gap = gap;
		assert.equal(E.similarMarkGap(), gap);
	}
	for (const gap of [-1, NaN, Infinity, '1', undefined]) {
		data.model.similar_mark_gap = gap;
		assert.throws(() => E.similarMarkGap(), {
			message: `layout_analysis: similar_mark_gap ${gap} is not a number ≥ 0`
		});
	}
	data.model.similar_mark_gap = saved;
});
