// tools/test/analyzer-comparer/bug-user-metric-names.test.cjs

/**
 * ==============================================================================
 * MODULE: The Names a User Metric May Use, in the Page's Language
 * DESCRIPTION:
 * The list was written once, in the words of the first drawing, and kept them
 * after the language changed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { dom, strings } = require('../lib/comparer-mount.cjs');
const { say, run } = require('./heatmap-fixtures.cjs');

/** The list of the names a query may use follows the page's language. */
async function namesFollowLanguage({ page }) {
	const text = () => page.$('la-user-metrics-names').textContent;
	const word = 'layout_analysis.user_metrics.name_finger';
	assert.ok(text().includes(say(word)));
	globalThis._i18n_strings = strings('fr');
	page.document.dispatchEvent(new dom.Event('i18n:applied'));
	await page.settle();
	assert.ok(text().includes(strings('fr')[word]), 'the names are said in French');
	globalThis._i18n_strings = strings('en');
	page.document.dispatchEvent(new dom.Event('i18n:applied'));
	await page.settle();
}

run(
	'comparer user metric names',
	{
		search: '?details=qwerty',
		saved: { selected: ['qwerty'], tab: 'typing', userMetrics: [] }
	},
	[async ({ page }) => page.openView('custom'), namesFollowLanguage]
).catch((error) => {
	console.error(error);
	process.exit(1);
});
