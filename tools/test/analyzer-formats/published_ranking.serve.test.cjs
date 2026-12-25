// tools/test/analyzer-formats/published_ranking.serve.test.cjs

/**
 * ==============================================================================
 * MODULE: Published Ranking Tests
 * DESCRIPTION:
 * What board/published_ranking.js promises: the published scores for the key
 * they were made for and no other, nothing downloaded for another case, and a
 * ranking that does not load computed by the page instead.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');
const { createDocument } = require('./dom.cjs');

/** A page where a ranking file is published for a key (or none). */
function page(publishedKey) {
	const document = createDocument();
	const warnings = [];
	const engine = { hashText: (text) => `#${text}` };
	const ranking = load('board/library_ranking.js', 'LAYOUT_ANALYSIS_RANKING', {
		window: { LAYOUT_ANALYSIS: engine }
	});
	const window = { LAYOUT_ANALYSIS: engine, LAYOUT_ANALYSIS_RANKING: ranking };
	if (publishedKey !== undefined)
		window.LAYOUT_ANALYSIS_RANKING_FILE = { hash: `#${publishedKey}`, script: 'ranking.js' };
	const module = load('board/published_ranking.js', 'LAYOUT_ANALYSIS_PUBLISHED_RANKING', {
		window,
		document,
		console: { warn: (error) => warnings.push(error) }
	});
	const scripts = () => document.head.querySelectorAll('script');
	return { module, ranking, warnings, scripts };
}

/**
 * The promise, or a failure when it settles no way: a promise left pending
 * would let Node exit successfully with the test unfinished.
 */
function settled(promise) {
	let timer;
	const late = new Promise((_, reject) => {
		timer = setTimeout(() => reject(new Error('a promise was left pending')), 1000);
	});
	return Promise.race([promise, late]).finally(() => clearTimeout(timer));
}

module.exports = async () => {
	// ==================================
	// ======= 1/ Nothing to load =======
	// ==================================

	for (const published of [undefined, 'other']) {
		const none = page(published);
		assert.equal(await settled(none.module.publishedFor('mine')), null);
		assert.equal(none.scripts().length, 0, `published for ${published}: no download`);
	}

	// ==============================
	// ======= 2/ Served ============
	// ==============================

	const served = page('mine');
	const columns = (key) => ({
		key,
		incomplete: [false, true],
		total: [7, 3],
		metrics: Object.fromEntries(served.ranking.METRICS.map((id) => [id, [`${id}0`, `${id}1`]]))
	});
	const first = served.module.publishedFor('mine');
	const again = served.module.publishedFor('mine');
	assert.equal(served.scripts().length, 1, 'one download');
	assert.equal(served.scripts()[0].src, 'ranking.js');
	served.module.receive(columns('mine'));
	served.scripts()[0].onload();
	const rows = (at, incomplete, total) => ({
		incomplete,
		score: { total },
		metrics: Object.fromEntries(served.ranking.METRICS.map((id) => [id, `${id}${at}`]))
	});
	const expected = [rows(0, false, 7), rows(1, true, 3)];
	assert.deepStrictEqual(await settled(first), expected);
	assert.deepStrictEqual(await settled(again), expected);
	// The file is compared whole, not by its hash alone.
	served.module.receive(columns('a collision'));
	assert.equal(await settled(served.module.publishedFor('mine')), null);

	// ==============================
	// ======= 3/ Not loaded ========
	// ==============================

	const offline = page('mine');
	const asked = offline.module.publishedFor('mine');
	offline.scripts()[0].onerror();
	assert.equal(await settled(asked), null);
	assert.deepStrictEqual(
		offline.warnings.map((error) => error.message),
		['library ranking: ranking.js did not load']
	);
};
