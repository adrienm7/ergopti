// tools/test/analyzer-comparer/duel-limits.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer With Saved, Few or Many Layouts
 * DESCRIPTION:
 * Filters and frame restored from an earlier visit, one layout or none to
 * compare, and more layouts than the chart draws.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { corpusOf, someLayouts } = require('../lib/comparer-mount.cjs');
const { t, open, run } = require('./duel-helpers.cjs');

const LONG_TITLE = 'Correspondance professionnelle archivée depuis longtemps';

async function checkRestored() {
	const table = {
		columns: ['sfb'],
		name: 'e',
		family: 'gone',
		origin: 'registry',
		language: 'fr',
		complete: 'yes',
		min: 1,
		max: 900,
		query: 'sfb <'
	};
	const page = await open({
		saved: {
			selected: ['ergopti', 'ergol'],
			corpus: 'long',
			table,
			pick: { origin: 'registry', language: 'fr' },
			weights: { sfb: 77 }
		},
		// A link may name a layout that is not compared, and compare one with itself.
		search: '?details=bepo&versus=ergopti',
		host: { corpora: [{ ...corpusOf('long'), title: LONG_TITLE }] }
	});
	const fields = {
		'la-row-name': 'e',
		'la-row-family': '',
		'la-row-origin': 'registry',
		'la-row-language': 'fr',
		'la-row-complete': 'yes',
		'la-row-min': '1',
		'la-row-max': '900',
		'la-row-query': 'sfb <',
		'la-pick-origin': 'registry',
		'la-pick-language': 'fr'
	};
	for (const [id, value] of Object.entries(fields)) assert.equal(page.$(id).value, value, id);
	assert.notEqual(page.text('la-row-query-status'), '');
	await page.openView('overview');
	// A family no layout has any more filters nothing.
	assert.equal(page.chartRows().length, 2);
	assert.equal(page.$('la-now-text').title, LONG_TITLE);
	assert.ok(page.text('la-now-text').endsWith('…'));
	assert.equal(page.text('la-now-score'), t('layout_analysis.presets.own_settings'));
	// A detailed layout that is gone gives way to the first one, never compared with itself.
	assert.equal(page.$('la-frame-main').value, page.results[0].layout.id);
	assert.equal(page.results[0].layout.id, 'ergopti');
	assert.equal(page.$('la-frame-comp').value, '');
	assert.equal(page.all('#la-chart .la-versus').length, 0);
	page.restoreConsole();
}

/** One layout has nothing to face; none leaves the page empty. */
async function checkFewLayouts() {
	const one = await open({ saved: { selected: ['ergopti'], tab: 'duel' } });
	const bare = async (page) => {
		assert.equal(page.text('la-frame-diff-label'), t('layout_analysis.frame.diff_title_none'));
		assert.equal(page.$('la-frame-diff-none').hidden, false);
		assert.equal(page.$('la-frame-diff-wrap').hidden, true);
		assert.equal(page.$('la-frame-diff-table').children.length, 0);
	};
	await bare(one);
	assert.equal(one.$('la-row-min').value, '');
	assert.equal(one.$('la-row-max').value, '');
	one.restoreConsole();
	const none = await open({ saved: { selected: [], tab: 'duel' } });
	await bare(none);
	assert.deepEqual(none.values('la-frame-main'), ['']);
	assert.deepEqual(none.labels('la-frame-main'), [t('layout_analysis.status.empty')]);
	assert.deepEqual(none.values('la-frame-comp'), ['']);
	await none.openView('overview');
	assert.equal(none.chartRows().length, 0);
	assert.equal(none.$('la-leaders').closest('section').hidden, true);
	none.restoreConsole();
}

/** More layouts than the chart draws, enough for percentiles. */
async function checkLongRanking() {
	const page = await open({
		saved: { selected: someLayouts(42), table: { columns: ['sfb'] } }
	});
	assert.equal(page.results.length, 42);
	const note = () => page.document.getElementById('la-chart-more');
	assert.equal(page.chartRows().length, 40);
	assert.equal(note().textContent, t('layout_analysis.chart.more', { shown: 40, total: 42 }));
	assert.equal(note().className, 'la-muted');
	assert.equal(note().previousSibling, page.$('la-chart'));
	// Redrawn, the line is replaced, never repeated; with all shown it goes.
	await page.choose('la-row-min', '-10000');
	assert.equal(page.all('#la-chart-more').length, 1);
	await page.choose('la-row-name', 'ergo');
	assert.equal(note(), null);
	await page.choose('la-row-name', '');
	// A metric's cell says where its value stands; a difference does not.
	await page.openView('table');
	const cells = () => Array.from(page.one('#la-table tbody tr').children);
	assert.deepEqual(
		cells().map((cell) => cell.querySelectorAll('.la-pct').length),
		[0, 0, 0, 1]
	);
	await page.press('la-table-relative');
	assert.equal(page.all('#la-table .la-pct').length, 0);
	page.restoreConsole();
}

run('comparer saved, few and many layouts', async () => {
	// The first mount loads the engine, which the saved visit's corpus needs.
	await checkFewLayouts();
	await checkRestored();
	await checkLongRanking();
});
