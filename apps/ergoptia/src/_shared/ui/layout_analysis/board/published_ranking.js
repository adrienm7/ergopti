// packages/analysis/analyzer/src/web/board/published_ranking.js

/**
 * ==============================================================================
 * MODULE: Published Ranking of the Layout Library
 * DESCRIPTION:
 * Scoring the whole library takes seconds. The site's build scores the default
 * case (site-library-ranking.cjs) and the page reads that result here; every
 * other case is scored in the page.
 *
 * FEATURES & RATIONALE:
 * 1. It serves only the key it was made for, compared whole; the build makes it
 *    from the data and the engine it publishes.
 * 2. The key's hash travels with the page, so a visitor with other settings
 *    downloads nothing.
 * 3. A ranking that does not load is computed, as where none is published (the
 *    app): the reader waits, and nothing is wrong.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page.
// eslint-disable-next-line no-unused-vars
var LAYOUT_ANALYSIS_PUBLISHED_RANKING = (function () {
	'use strict';

	const RANKING = window.LAYOUT_ANALYSIS_RANKING;
	// The published ranking by columns, once its script ran (receive).
	let published = null;
	let loading = null;

	/** The scores of a ranking by columns, in order. */
	function fromColumns({ incomplete, total, metrics }) {
		return total.map((value, at) => ({
			incomplete: incomplete[at],
			score: { total: value },
			metrics: Object.fromEntries(RANKING.METRICS.map((id) => [id, metrics[id][at]]))
		}));
	}

	/**
	 * Takes the published ranking; called by its script.
	 * @param {object} columns - the build's toColumns().
	 */
	function receive(columns) {
		published = columns;
	}

	function load(script) {
		loading ??= new Promise((resolve, reject) => {
			const node = document.createElement('script');
			node.src = script;
			node.onload = resolve;
			node.onerror = () => reject(new Error(`library ranking: ${script} did not load`));
			document.head.append(node);
		});
		return loading;
	}

	/**
	 * The scores published for a key.
	 * @param {string} key - LAYOUT_ANALYSIS_RANKING.keyOf().
	 * @returns {Promise<object[]|null>} scoreOf()'s of its layouts, in order;
	 *   null when they are to be computed.
	 */
	async function publishedFor(key) {
		const file = window.LAYOUT_ANALYSIS_RANKING_FILE;
		if (!file || file.hash !== window.LAYOUT_ANALYSIS.hashText(key)) return null;
		try {
			await load(file.script);
		} catch (error) {
			console.warn(error);
			return null;
		}
		return published.key === key ? fromColumns(published) : null;
	}

	return Object.freeze({ receive, publishedFor });
})();
