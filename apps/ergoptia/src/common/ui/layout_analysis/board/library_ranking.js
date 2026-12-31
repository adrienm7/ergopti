// packages/analysis/analyzer/src/web/board/library_ranking.js

/**
 * ==============================================================================
 * MODULE: Ranking of the Layout Library
 * DESCRIPTION:
 * What the editor's analysis ranks the edited layout against: the score and the
 * listed metrics of every library layout, on one corpus, keyboard and set of
 * settings.
 *
 * FEATURES & RATIONALE:
 * 1. One way to score, for the page and for the site's build, which scores the
 *    default case in advance (published_ranking.js).
 * 2. The key names all a ranking depends on, the ranked layouts included, so a
 *    ranking kept or published serves no other case.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page.
// eslint-disable-next-line no-unused-vars
var LAYOUT_ANALYSIS_RANKING = (function () {
	'use strict';

	const E = window.LAYOUT_ANALYSIS;
	// The metrics the panel lists; the Comparer shows them all.
	const METRICS = [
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

	/**
	 * What a ranking depends on.
	 * @param {object} on
	 * @param {string} on.corpus - The corpus's id.
	 * @param {string} on.textMode - FILES.TEXT_MODES.
	 * @param {number} on.typed - The corpus typed with the shortcuts; 0 for none.
	 * @param {string} on.keyboard
	 * @param {string} on.format - The keyboard format.
	 * @param {object} on.settings - LAYOUT_ANALYSIS_SCORE_SETTINGS.analysisOptions().
	 * @param {Array<{id: string}>} on.pool - The ranked layouts, in order.
	 * @returns {string}
	 */
	function keyOf({ corpus, textMode, typed, keyboard, format, settings, pool }) {
		const ids = pool.map((layout) => layout.id);
		return JSON.stringify([corpus, textMode, typed, keyboard, format, settings, ids]);
	}

	/**
	 * One layout's place in a ranking: whether it is complete, and its score
	 * (what E.rankOrder compares).
	 * @param {object} layout
	 * @param {object} tables - Its prepared tables.
	 * @param {object} options - E.analyse()'s: the keyboard, the format and the settings.
	 * @returns {{incomplete: boolean, score: {total: number}, metrics: object}}
	 */
	function scoreOf(layout, tables, options) {
		const r = E.analyse(layout, tables, options);
		return {
			incomplete: r.incomplete,
			score: { total: r.score.total },
			// For each listed metric's percentile among the ranked layouts.
			metrics: Object.fromEntries(METRICS.map((id) => [id, r.metrics[id]]))
		};
	}

	return Object.freeze({ METRICS, keyOf, scoreOf });
})();
