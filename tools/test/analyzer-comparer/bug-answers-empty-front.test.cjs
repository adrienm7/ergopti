// tools/test/analyzer-comparer/bug-answers-empty-front.test.cjs

/**
 * ==============================================================================
 * MODULE: A Comparison Without a Complete Layout
 * DESCRIPTION:
 * The Pareto view's answer drew the layouts no other beats; when every shown
 * layout is incomplete there is none, and drawing nothing threw « a chart
 * needs finite numbers ». The answer now says so in words, without a chart.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, strings } = require('../lib/comparer-mount.cjs');

// Two letters only: it cannot type the space or the alphabet.
const PARTIAL = { id: 'partial', name: 'Partial', rows: { KeyA: ['a', 'A', null, null] } };

async function main() {
	const page = await mount({
		host: { layouts: [PARTIAL] },
		saved: { selected: ['partial'], selectionChosen: true }
	});
	await page.openView('pareto');
	const title = strings('en')['layout_analysis.answer.front'];
	assert.equal(
		page.one('.answer-title').textContent,
		title.replace('{k}', '0').replace('{n}', '1')
	);
	assert.equal(page.one('.answer-drawing').innerHTML, '');
	assert.equal(page.one('.answer-figure').hidden, true);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
