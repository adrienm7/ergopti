// tools/test/lib/competitors-judged.cjs

/**
 * ==============================================================================
 * MODULE: Judged Competitors Checks
 * DESCRIPTION:
 * The part of test-competitors.cjs about the products a family's page
 * describes: their strengths, weaknesses and best use are required, translated,
 * and the age of their last known activity is watched.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const competitors = require('../../lib/site/competitors/competitors.cjs');
const { translate } = require('../../lib/site/competitors/competitors-translation.cjs');

/**
 * Plants a described product, whole then broken.
 * @param {object} gate The gate's own helpers: run and refused, file and entry, a product that
 *   passes the schema and the folder of a planted module.
 */
function checkJudgements({ run, refused, file, entry, product, dir }) {
	const described = {
		...product,
		category: 'layout-analyzer',
		description: 'Measures.',
		strengths: ['Exact.'],
		weaknesses: ['Slow.'],
		best_for: 'Long texts.',
		activity: { when: '2026-04', source: product.url, checked: '2026-01-02' }
	};
	const judged = (product) => [{ dir: dir, text: file([entry({ product })]) }];
	const old = competitors.staleFacts(run(judged(described)), '2026-12-21');
	assert.deepEqual(
		old.map(({ what }) => what),
		['planted activity'],
		'an old reading of the activity is stale'
	);
	for (const key of ['strengths', 'weaknesses', 'best_for'])
		refused(judged({ ...described, [key]: undefined }), new RegExp(`without its « ${key} »`, 'u'));
	refused(judged({ ...described, weaknesses: [] }), /without its « weaknesses »/u);
	refused(
		judged({ ...described, activity: { ...described.activity, when: 'last spring' } }),
		/activity\/when/u
	);
	assert.throws(
		() => translate(run(judged(described)), new Map([[dir, { free: 'gratuit' }]]), 'fr'),
		/« Slow\. » is missing/u,
		'a weakness without its French is refused'
	);
}

module.exports = { checkJudgements };
