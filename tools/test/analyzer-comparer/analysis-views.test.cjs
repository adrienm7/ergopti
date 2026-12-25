// tools/test/analyzer-comparer/analysis-views.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Views Drawing Gate
 * DESCRIPTION:
 * Only the view on screen is drawn, on the layout chosen in the frame, with the
 * names of languages, metrics, directions and classes in the page's language.
 *
 * FEATURES & RATIONALE:
 * 1. The library is cut to three French and three English layouts and a German
 *    one, so the order of the languages is worked out by hand.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, read } = require('../lib/comparer-mount.cjs');
const h = require('./analysis-helpers.cjs');

const french = h.stringsOf('fr');
const LIBRARY = ['qwerty', 'azerty', 'bepo', 'ergol', 'aptv3', 'morgenstern', 'graphite'];

// What each view draws once it is on screen, and nothing before.
const DRAWN = {
	table: ['la-table'],
	pareto: ['la-pareto-table', 'la-pareto-chart'],
	details: ['la-heatmap', 'la-contributions', 'la-standing'],
	load: ['la-fingers', 'la-hands-rows', 'la-travel'],
	chains: [
		'la-ngrams-list',
		'la-worst',
		'la-bigram-classes',
		'la-trigram-classes',
		'la-movement',
		'la-matrix'
	],
	trace: ['la-words', 'la-trace-out'],
	typing: ['la-layers', 'la-typing-caption'],
	figures: ['la-metrics'],
	custom: ['la-user-metrics-list', 'la-user-metrics'],
	duel: ['la-frame-diff-table'],
	heatmaps: ['la-heats'],
	fingers: ['la-finger-table', 'la-hands', 'la-charts-fingers'],
	bigrams: ['la-charts-bigrams'],
	trigrams: ['la-trigram-mix', 'la-charts-trigrams'],
	rows: ['la-row-mix', 'la-travel-table', 'la-charts-rows'],
	misc: ['la-charts-misc']
};

const names = (page, id) => Array.from(page.$(id).options, (option) => option.textContent);

async function checkDrawing(page) {
	const drawn = (id) => page.$(id).childNodes.length > 0;
	for (const ids of Object.values(DRAWN))
		for (const id of ids) assert.equal(drawn(id), false, `${id} is drawn before its view`);
	for (const [view, ids] of Object.entries(DRAWN)) {
		await page.openView(view);
		for (const id of ids) assert.ok(drawn(id), `the view ${view} leaves ${id} empty`);
	}
}

/** The layout chosen in the frame is the one the « One layout » views show. */
async function checkChosen(page) {
	await page.openView('details');
	const second = page.$('la-frame-main').options[1];
	await page.choose('la-frame-main', second.value);
	assert.ok(page.text('la-details-title').includes(second.textContent));
	await page.openView('chains');
	assert.ok(page.text('la-ngrams-caption').includes(second.textContent));
}

/** Each metric chart is titled by its metric and says which way is better. */
async function checkDirections(page) {
	const E = read('LAYOUT_ANALYSIS');
	const direction = {
		lower: french('analysers.better.lower'),
		higher: french('analysers.better.higher'),
		none: french('details.verdict_none')
	};
	await page.openView('misc');
	const seen = new Set();
	for (const title of page.all('#la-charts-misc h3[id^="la-chart-"]')) {
		const id = title.id.slice('la-chart-'.length);
		const { better } = E.METRICS[id];
		seen.add(better);
		assert.ok(title.textContent.startsWith(french(`metric.${id}`)), title.textContent);
		assert.equal(
			title.parentNode.querySelector('.la-direction').textContent,
			direction[better],
			id
		);
	}
	assert.deepEqual([...seen].sort(), ['higher', 'lower', 'none']);
}

async function checkClassNames(page) {
	await page.openView('trigrams');
	const heads = Array.from(page.all('#la-table-trigram_mix thead th'), (th) => th.textContent);
	const wanted = ['metric.roll3_in', 'metric.redirect'];
	wanted.push('classes.roll_mixed', 'classes.same_finger');
	for (const key of wanted)
		assert.ok(
			heads.some((head) => head.startsWith(french(key))),
			`${french(key)} in ${heads.join(', ')}`
		);
	await page.openView('pareto');
	const values = Array.from(page.$('la-pareto-x').options);
	assert.equal(values[0].textContent, french('pareto.mark'));
	const sfb = values.find((option) => option.value === 'sfb');
	assert.equal(sfb.textContent, french('metric.sfb'));
}

/** A view of one layout, opened on a comparison of none, shows nothing. */
async function checkNothing() {
	const page = await mount({
		saved: { selected: [], tab: 'details' },
		before: () => h.harness(LIBRARY)
	});
	assert.equal(page.$('la-heatmap').childNodes.length, 0);
	assert.equal(page.text('la-table-count'), '');
}

async function main() {
	const page = await mount({
		saved: { selected: ['bepo', 'ergol'] },
		locale: 'fr',
		before: () => h.harness(LIBRARY)
	});
	// Languages in the page's language, capitalised, most frequent first, ties by name.
	const languages = [french('filter.language_all'), 'Anglais', 'Français', 'Allemand'];
	assert.deepEqual(names(page, 'la-row-language'), languages);
	assert.deepEqual(names(page, 'la-pick-language'), languages);
	await checkDrawing(page);
	await checkChosen(page);
	await checkDirections(page);
	await checkClassNames(page);
	await checkNothing();
	console.log('OK: the Comparer draws the view on screen, in its own words.');
	process.exit(0);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
