// tools/test/analyzer-formats/library_ranking.score.test.cjs

/**
 * ==============================================================================
 * MODULE: Library Ranking Tests
 * DESCRIPTION:
 * What board/library_ranking.js promises: a key naming all a ranking depends
 * on, and of each layout what the ranking and its percentiles read.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

module.exports = async () => {
	const calls = [];
	let analysis;
	const engine = {
		analyse(...args) {
			calls.push(args);
			return analysis;
		}
	};
	const ranking = load('board/library_ranking.js', 'LAYOUT_ANALYSIS_RANKING', {
		window: { LAYOUT_ANALYSIS: engine }
	});
	const listed = [
		'sfb',
		'sfs',
		'lsb',
		'scissors',
		'redirect_bad',
		'roll_in',
		'alternation',
		'home_row',
		'distance',
		'pinky_load',
		'finger_imbalance',
		'shortcut_left',
		'unsupported',
		'distinct_chars',
		'coverage_bonus',
		'simplicity'
	];
	// The published ranking and the page share these columns.
	assert.deepStrictEqual([...ranking.METRICS], listed);

	// ==============================
	// ======= 1/ One layout ========
	// ==============================

	const metrics = Object.fromEntries([...listed, 'not_listed'].map((id, at) => [id, at]));
	analysis = { incomplete: true, score: { total: 42, parts: {} }, metrics, detail: {} };
	const [layout, tables, options] = [{ id: 'a' }, { uni: [] }, { keyboard: 'iso' }];
	const scored = ranking.scoreOf(layout, tables, options);
	assert.deepStrictEqual(calls, [[layout, tables, options]]);
	const { not_listed: left, ...kept } = metrics;
	assert.equal(left, listed.length);
	assert.deepStrictEqual(scored, { incomplete: true, score: { total: 42 }, metrics: kept });

	// ==============================
	// ======= 2/ The key ===========
	// ==============================

	const on = {
		corpus: 'fr',
		textMode: 'text',
		typed: 0,
		keyboard: 'iso',
		format: 'ansi',
		settings: { weights: { sfb: 1 } },
		pool: [{ id: 'a' }, { id: 'b' }]
	};
	const key = ranking.keyOf(on);
	// A layout's keys are not the key: its id is.
	assert.equal(ranking.keyOf({ ...on, pool: [{ id: 'a', rows: {} }, { id: 'b' }] }), key);
	const changed = {
		corpus: 'en',
		textMode: 'code',
		typed: 1,
		keyboard: 'ergodox',
		format: 'iso',
		settings: { weights: { sfb: 2 } },
		pool: [{ id: 'b' }, { id: 'a' }]
	};
	for (const [field, value] of Object.entries(changed))
		assert.notEqual(ranking.keyOf({ ...on, [field]: value }), key, field);
};
