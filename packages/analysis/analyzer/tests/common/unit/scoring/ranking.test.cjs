// packages/analysis/analyzer/tests/common/unit/scoring/ranking.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Ranking Test
 * DESCRIPTION:
 * rank(), compare(), diff(), rescore() and the QWERTY reference every mark is
 * read against (layout-analysis.md, « API » and « Mark »), on results written
 * by hand and layouts of a few keys.
 *
 * WHAT IS CHECKED:
 * 1. The ranking order: complete first, then the higher score.
 * 2. diff(): values, differences and verdicts.
 * 3. rescore(): new weights and run scale, refusals that change nothing.
 * 4. The reference measures follow the options and the access weights.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('scoring: ranking');

// The reference types « é » two ways: through AltGr or through a dead key, so
// its ways follow the access weights.
const REFERENCE = {
	id: 'qwerty',
	name: 'Reference',
	rows: {
		KeyF: ['f', null, null, null],
		KeyE: ['e', null, 'é', null],
		KeyD: [{ dead: 'x' }, null, null, null],
		KeyJ: ['j', null, null, null]
	},
	dead: { x: { e: 'é' } }
};

const { engine: E } = loadAnalysis({
	change(data) {
		// The reference is not the library's first layout: it is found by its id.
		data.layouts = [{ id: 'other', rows: { KeyA: ['f', null, null, null] } }, REFERENCE];
		data.model.substitutions = {};
	}
});

// ===========================
// ======= 1/ Ranking ========
// ===========================

const scored = (name, total, incomplete = false) => ({ name, incomplete, score: { total } });
const names = (results) => results.map((result) => result.name);

check('complete layouts come first, each group by score', () => {
	const results = [
		scored('low', -10),
		scored('broken', 100, true),
		scored('high', 5),
		scored('worse', 50, true)
	];
	const ranked = E.rank(results);
	assert.deepStrictEqual(names(ranked), ['high', 'low', 'broken', 'worse']);
	assert.deepStrictEqual(
		ranked.map((result) => result.rank),
		[1, 2, 3, 4]
	);
	// The given list keeps its order.
	assert.deepStrictEqual(names(results), ['low', 'broken', 'high', 'worse']);
	assert.equal(E.rankOrder(scored('a', 3), scored('b', 1)), -2);
	assert.equal(E.rankOrder(scored('a', 3, true), scored('b', 1)), 1);
	assert.equal(E.rankOrder(scored('a', 1), scored('b', 3, true)), -1);
});

check('a result that does not say whether it is complete is refused', () => {
	const message = 'layout_analysis: a ranked result says whether it is complete';
	const silent = { score: { total: 1 } };
	assert.throws(() => E.rankOrder(silent, scored('b', 1)), { message });
	assert.throws(() => E.rankOrder(scored('a', 1), silent), { message });
});

check('compare analyses on one text and ranks', () => {
	const partial = { id: 'partial', rows: { KeyF: ['f', null, null, null] } };
	const home = { id: 'home', rows: { ...REFERENCE.rows }, dead: REFERENCE.dead };
	const results = E.compare([partial, home], E.ngramsFromText('fjfjfee'));
	// Neither types all 26 letters; « home » types the whole text.
	assert.deepStrictEqual(
		results.map((result) => [result.layout.id, result.rank]),
		[
			['home', 1],
			['partial', 2]
		]
	);
});

// ===========================
// ======= 2/ diff ===========
// ===========================

/** A result with every metric at `value`, a few replaced. */
const measured = (value, mark, replaced = {}) => ({
	metrics: { ...Object.fromEntries(Object.keys(E.METRICS).map((id) => [id, value])), ...replaced },
	score: { mark }
});

check('diff gives each value, the difference and who the metric prefers', () => {
	const out = E.diff(
		measured(2, 120, { sfb: 5, roll_in: 6, repeat: 9, lsb: 1, roll_out: 1 }),
		measured(2, 110)
	);
	assert.deepStrictEqual(out.metrics.sfb, { a: 5, b: 2, delta: 3, verdict: 'worse' });
	assert.deepStrictEqual(out.metrics.lsb, { a: 1, b: 2, delta: -1, verdict: 'better' });
	assert.deepStrictEqual(out.metrics.roll_in, { a: 6, b: 2, delta: 4, verdict: 'better' });
	assert.deepStrictEqual(out.metrics.roll_out, { a: 1, b: 2, delta: -1, verdict: 'worse' });
	assert.deepStrictEqual(out.metrics.repeat, { a: 9, b: 2, delta: 7, verdict: 'none' });
	assert.deepStrictEqual(out.metrics.sfs, { a: 2, b: 2, delta: 0, verdict: 'same' });
	assert.deepStrictEqual(Object.keys(out.metrics), Object.keys(E.METRICS));
	assert.deepStrictEqual(out.score, { a: 120, b: 110, delta: 10, verdict: 'better' });
	assert.equal(E.diff(measured(1, 90), measured(1, 100)).score.verdict, 'worse');
	assert.equal(E.diff(measured(1, 90), measured(1, 90)).score.verdict, 'same');
});

check('diff needs every metric and both scores', () => {
	const full = measured(1, 100);
	const refuses = (a, b, what) =>
		assert.throws(() => E.diff(a, b), { message: `layout_analysis: diff needs ${what}` });
	const lacking = measured(1, 100, { lsb: undefined });
	const broken = measured(1, 100, { sfs: NaN });
	refuses(lacking, full, 'the metric lsb on both results');
	refuses(full, broken, 'the metric sfs on both results');
	refuses({ metrics: full.metrics }, full, 'both scores');
	refuses(full, { metrics: full.metrics }, 'both scores');
});

// ===========================
// ======= 3/ rescore ========
// ===========================

const CORPUS = E.prepareNgrams(E.ngramsFromText('fefjééfj fefjfef'));
const home = () => E.analyse({ ...REFERENCE, id: 'home' }, CORPUS);
const stretched = () =>
	E.analyse(
		{
			id: 'stretched',
			rows: {
				KeyF: ['f', null, null, null],
				KeyY: ['e', null, 'é', null],
				KeyJ: ['j', null, null, null]
			}
		},
		CORPUS
	);

check('rescore applies new weights, floors and grades, and ranks again', () => {
	const results = [stretched(), home()];
	const before = results.map((result) => result.score.total);
	const zero = Object.fromEntries(Object.keys(E.defaultWeights()).map((id) => [id, 0]));
	delete zero.modifier_usage;
	delete zero.altgr_usage;
	delete zero.dead_key_usage;
	// The distance alone: what it takes is its graded value, above its floor.
	const weights = { ...zero, distance: 2 };
	const grades = { distance: { index: 3, middle: 3, ring: 3, pinky: 3, thumb: 3 } };
	const out = E.rescore(results, weights, { distance: 1 }, grades);
	assert.deepStrictEqual(
		out.map((result) => result.rank),
		[1, 2]
	);
	for (const result of out) {
		const distance = -2 * (3 * result.metrics.distance - 1);
		assert.ok(Math.abs(result.score.contributions.distance - distance) < 1e-9);
		assert.equal(result.score.weights.distance, 2);
		assert.equal(result.score.floors.distance, 1);
		assert.equal(result.score.grades.distance.index, 3);
	}
	assert.ok(out[0].score.total > out[1].score.total);
	assert.notDeepStrictEqual(
		results.map((result) => result.score.total),
		before
	);
});

check('rescore shows hand_run by its new scale', () => {
	const result = home();
	const flat = Object.fromEntries(E.GRADES.hand_run.map((grade) => [grade, 1]));
	flat.growth = 0;
	assert.ok(result.metrics.hand_run > 0);
	E.rescore([result], {}, undefined, { hand_run: flat });
	assert.equal(result.metrics.hand_run, 0);
	assert.equal(result.score.contributions.hand_run, -0);
});

check('rescore refuses other access weights than the ways were chosen by', () => {
	const result = home();
	const defaults = E.defaultWeights();
	for (const id of E.ACCESS_WEIGHTS)
		assert.throws(() => E.rescore([result], { [id]: defaults[id] + 1 }), {
			message:
				`layout_analysis: ${id} chooses the ways of typing; ` + 'analyse again instead of rescore'
		});
	// The same ones given again are accepted.
	assert.equal(E.rescore([result], defaults)[0], result);
});

check('rescore needs analyse() results', () => {
	const message = 'layout_analysis: rescore needs analyse() results';
	assert.throws(() => E.rescore([{}]), { message });
	assert.throws(() => E.rescore([{ typing: {} }]), { message });
});

check('rescore leaves every result as it was when a mark is refused', () => {
	const results = [home(), stretched()];
	const before = results.map((result) => [result.metrics.hand_run, result.score]);
	// Rewards alone: QWERTY costs nothing.
	const rewards = Object.fromEntries(Object.keys(E.defaultWeights()).map((id) => [id, 0]));
	Object.assign(rewards, E.accessWeights(), { char_coverage: 100 });
	for (const id of E.ACCESS_WEIGHTS) rewards[id] = E.defaultWeights()[id];
	const scale = { hand_run: { growth: 5, length_2: 4 } };
	assert.throws(() => E.rescore(results, rewards, undefined, scale), {
		code: 'mark_reference_cost'
	});
	results.forEach((result, i) => {
		assert.equal(result.metrics.hand_run, before[i][0]);
		assert.equal(result.score, before[i][1]);
	});
});

// =====================================
// ======= 4/ The reference ============
// =====================================

/** What QWERTY measures on the corpus with some options, measured apart. */
const qwerty = (options) => {
	const out = E.measure(REFERENCE, CORPUS, options);
	return { id: 'qwerty', metrics: out.metrics, parts: out.parts };
};

check('the reference is QWERTY measured with the same options', () => {
	const load = { lp: 0, lr: 0, lm: 0, li: 50, ri: 50, rm: 0, rr: 0, rp: 0 };
	// Weights that make the reference type « é » through the dead key, or not.
	const altgr = { weights: { altgr_usage: 100 } };
	const dead = { weights: { dead_key_usage: 100 } };
	assert.notEqual(qwerty(altgr).metrics.altgr_usage, qwerty(dead).metrics.altgr_usage);
	for (const options of [
		{},
		altgr,
		dead,
		{ idealLoad: load },
		{ typing: 'fixed' },
		{ keyGroups: true }
	]) {
		const result = E.analyse({ id: 't', rows: REFERENCE.rows }, CORPUS, options);
		assert.deepStrictEqual(result.referenceBasis, qwerty(options), JSON.stringify(options));
	}
});

check('a caller that edits its reference does not edit the next one', () => {
	const first = home();
	first.referenceBasis.metrics.sfb = 999;
	assert.deepStrictEqual(home().referenceBasis, qwerty({}));
});

check('a reference layout outside the library is refused', () => {
	const { engine } = loadAnalysis({
		change(data) {
			data.model.reference_layout = 'nowhere';
		}
	});
	assert.throws(() => engine.referenceLayout(), {
		message: 'layout_analysis: reference layout nowhere is not in the library'
	});
	assert.equal(E.referenceLayout(), 'qwerty');
});
