// packages/analysis/analyzer/tests/common/unit/keyboards/metric_catalogue.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Metric Catalogue Test
 * DESCRIPTION:
 * The constants the engine publishes for the pages: the metric catalogue, the
 * display digits, the access weights, the grade tables, the refusal class and
 * the corpus hash.
 *
 * WHAT IS CHECKED:
 * 1. METRICS: unit, direction and denominator of every metric, as the metric
 *    table and the « Shares » paragraph of layout-analysis.md give them.
 * 2. metricDigits: a count none, a distance one, a share two.
 * 3. The frozen grade tables and access weights (« Graded costs »,
 *    « Access weights »).
 * 4. AnalysisError: the stable code and values a page translates.
 * 5. hashText: FNV-1a 32-bit, against the published vectors.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('keyboards: metric_catalogue');
const { engine: E } = loadAnalysis();

// ================================
// ======= 1/ The catalogue =======
// ================================

// Transcribed by hand from the « Metrics » table (unit, better) and from the
// « Shares » paragraph (what each is a share of) of layout-analysis.md.
const EXPECTED = [
	['%', 'lower', 'bigrams', 'sfb lsb scissors half_scissors pinky_ring row_jump'],
	['%', 'none', 'bigrams', 'repeat hand_change'],
	['%', 'higher', 'bigrams', 'roll_in roll_out'],
	['%', 'lower', 'trigrams', 'sfs redirect redirect_bad'],
	['%', 'higher', 'trigrams', 'roll3_in roll3_out alternation'],
	['mm', 'lower', 'ngrams', 'sfb_distance'],
	['mm', 'lower', 'characters', 'distance'],
	['%', 'lower', 'keystrokes', 'hand_run finger_imbalance hand_imbalance pinky_load outer_column'],
	['%', 'higher', 'keystrokes', 'home_row'],
	['%', 'none', 'keystrokes', 'top_row bottom_row number_row'],
	['%', 'lower', 'characters', 'modifier_usage altgr_usage dead_key_usage unsupported'],
	['%', 'none', 'characters', 'context_key_usage'],
	['%', 'higher', 'characters', 'compact_fit'],
	['%', 'higher', 'layout', 'char_coverage direct_digits shortcut_left coverage_bonus simplicity'],
	['chars', 'none', 'layout', 'distinct_chars']
];

const expected = Object.fromEntries(
	EXPECTED.flatMap(([unit, better, of, ids]) =>
		ids.split(' ').map((id) => [id, { unit, better, of }])
	)
);

check('every metric has the documented unit, direction and denominator', () => {
	assert.deepStrictEqual({ ...E.METRICS }, expected);
});

check('a count shows no decimal, a distance one, a share two', () => {
	const digits = { chars: 0, mm: 1, '%': 2 };
	for (const [id, { unit }] of Object.entries(expected))
		assert.equal(E.metricDigits(id), digits[unit], id);
});

// =======================================
// ======= 2/ Published constants ========
// =======================================

check('the access weights are the three costs of reaching a character, frozen', () => {
	assert.deepStrictEqual(E.ACCESS_WEIGHTS, ['modifier_usage', 'altgr_usage', 'dead_key_usage']);
	assert.ok(Object.isFrozen(E.ACCESS_WEIGHTS));
});

check('the default levels are base, shift, altgr and shift_altgr', () => {
	assert.deepStrictEqual(E.LAYER_IDS, ['base', 'shift', 'altgr', 'shift_altgr']);
});

check('the grade tables list the documented kinds of events', () => {
	assert.deepStrictEqual(
		{ ...E.GRADES },
		{
			sfb: ['same_row', 'one_row', 'two_rows'],
			row_jump: ['adjacent', 'one_apart', 'index_pinky', 'one_row', 'two_rows'],
			distance: ['pinky', 'ring', 'middle', 'index', 'thumb'],
			alternation: ['rewarded'],
			hand_run: ['length_1', 'length_2', 'length_3', 'length_4', 'length_5', 'length_6', 'growth']
		}
	);
	assert.ok(Object.isFrozen(E.GRADES));
	for (const [metric, table] of Object.entries(E.GRADES)) assert.ok(Object.isFrozen(table), metric);
});

check('alternation is a switch and hand_run a run scale, the others factors', () => {
	assert.equal(E.GRADE_SWITCH, 'switch');
	assert.equal(E.GRADE_RUN, 'run');
	assert.deepStrictEqual({ ...E.GRADE_KINDS }, { alternation: 'switch', hand_run: 'run' });
	assert.ok(Object.isFrozen(E.GRADE_KINDS));
});

check('the skipgram discount of sfb_distance and the percentile minimum', () => {
	assert.equal(E.SFS_DISTANCE_SHARE, 0.5);
	assert.equal(E.PERCENTILE_MIN_REFERENCES, 20);
});

// ======================================
// ======= 3/ Refusals and hashes =======
// ======================================

check('a refusal carries a stable code, its values and a prefixed message', () => {
	const values = { key: 'Nope' };
	const error = new E.AnalysisError('some_code', values, 'what went wrong');
	assert.ok(error instanceof Error);
	assert.equal(error.name, 'AnalysisError');
	assert.equal(error.code, 'some_code');
	assert.equal(error.values, values);
	assert.equal(error.message, 'layout_analysis: what went wrong');
});

check('hashText is FNV-1a 32-bit in eight hexadecimal digits', () => {
	// Vectors of the FNV reference (draft-eastlake-fnv).
	assert.equal(E.hashText(''), '811c9dc5');
	assert.equal(E.hashText('a'), 'e40c292c');
	assert.equal(E.hashText('foobar'), 'bf9cf968');
});

check('a hash below 2^28 keeps its leading zeros', () => {
	const PRIME = 16777619n;
	const OFFSET = 2166136261n;
	const reference = (text) => {
		let hash = OFFSET;
		for (let i = 0; i < text.length; i++)
			hash = ((hash ^ BigInt(text.charCodeAt(i))) * PRIME) % 2n ** 32n;
		return hash;
	};
	let n = 0;
	while (reference(`t${n}`) >= 2n ** 28n) n += 1;
	assert.equal(E.hashText(`t${n}`), reference(`t${n}`).toString(16).padStart(8, '0'));
	assert.equal(E.hashText(`t${n}`)[0], '0');
});

check('the space weighs nothing in the similarity of two layouts', () => {
	// Every layout types it on the space bar.
	const weights = E.similarityWeights(E.ngramsFromText('a a b'));
	assert.deepStrictEqual(Object.fromEntries(weights), { a: 2, b: 1 });
});
