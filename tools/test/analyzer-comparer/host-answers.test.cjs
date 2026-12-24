// tools/test/analyzer-comparer/host-answers.test.cjs

/**
 * ==============================================================================
 * MODULE: The answers of the mounted Comparer
 * DESCRIPTION:
 * What the answer block and the measure search say of the comparison on each
 * view, from the values the page hands them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { own, open, read, corpusOf, libraryEntry, tr, watch, input } = require('./host-helpers.cjs');

const wait = () => new Promise((done) => setTimeout(done, 5));

/** A library layout under another id and name. */
function copyOf(id, newId, name, more) {
	return { ...libraryEntry(id), id: newId, name, ...more };
}

/** What the answer block of the view on screen says, and how it writes numbers. */
function readers(page) {
	return {
		title: () => page.text('answer_title'),
		note: () => page.one('.answer-note').textContent,
		figure: () => page.one('.answer-figure strong').textContent,
		drawing: () => page.one('.answer-drawing').textContent
	};
}

const written = (value, digits) =>
	value.toLocaleString('en', { minimumFractionDigits: digits, maximumFractionDigits: digits });
const sentence = (key) => `${tr(key).replace(/^./, (c) => c.toUpperCase())}.`;

async function typingAnswer(page, seen) {
	const { title, figure } = readers(page);
	const [best] = seen.results;
	const name = seen.results[0].layout.name;
	const share = (value) => `${written(value, 1)}%`;
	await page.openView('typing');
	assert.equal(
		title(),
		tr('layout_analysis.answer.layers', { a: name, v: share(best.metrics.modifier_usage) })
	);
	assert.equal(figure(), share(best.metrics.modifier_usage));
	assert.equal(
		page.one('.answer-figure small').textContent,
		tr('layout_analysis.metric.modifier_usage')
	);

	// Only the boards the side-by-side view draws take part.
}

async function heatmapAnswers(page, seen) {
	const E = read('LAYOUT_ANALYSIS');
	const { title, note, figure } = readers(page);
	const name = seen.results[0].layout.name;
	const digits = (id) => E.metricDigits(id);
	await page.openView('heatmaps');
	const row = seen.results.slice(0, 2).sort((a, b) => b.metrics.home_row - a.metrics.home_row)[0];
	const neo = seen.results.find((r) => r.layout.name === 'Neo');
	assert.ok(neo.metrics.home_row > row.metrics.home_row && neo.rank > 2);
	assert.equal(
		title(),
		tr('layout_analysis.answer.best_on', {
			metric: tr('layout_analysis.metric.home_row'),
			a: row.layout.name
		})
	);
	assert.equal(note(), sentence('layout_analysis.analysers.better.higher'));
	assert.equal(
		figure().replace(/\u00a0/g, ''),
		`${written(row.metrics.home_row, digits('home_row'))}%`
	);

	await page.openView('fingers');
	assert.equal(note(), sentence('layout_analysis.analysers.better.lower'));
}

async function traceAnswer(page, seen) {
	const E = read('LAYOUT_ANALYSIS');
	const { title, figure } = readers(page);
	const [best] = seen.results;
	const name = seen.results[0].layout.name;
	await page.openView('trace');
	const text = corpusOf('sample').tables.words;
	const efforts = E.wordEfforts(E.layoutFromRows(libraryEntry(best.layout.id)), text, {
		keyboard: 'iso',
		format: page.$('la-format').value,
		weights: E.defaultWeights(),
		idealLoad: E.defaultIdealLoad(),
		shortcuts: E.defaultShortcuts(),
		formWeights: E.defaultFormFactorWeights()
	});
	assert.equal(
		title(),
		tr('layout_analysis.answer.word', { a: name, word: efforts.words[0].word })
	);
	assert.equal(figure(), written(efforts.words[0].effort, 1));
}

async function paretoAnswer(page, seen) {
	const E = read('LAYOUT_ANALYSIS');
	const { title, note, drawing } = readers(page);
	const name = seen.results[0].layout.name;
	const digits = (id) => E.metricDigits(id);
	await page.openView('pareto');
	assert.equal(note(), `${tr('layout_analysis.metric.sfb')} · ${tr('layout_analysis.metric.lsb')}`);
	const beaten = (r) =>
		seen.results.some(
			(o) =>
				o.metrics.sfb <= r.metrics.sfb &&
				o.metrics.lsb <= r.metrics.lsb &&
				(o.metrics.sfb < r.metrics.sfb || o.metrics.lsb < r.metrics.lsb)
		);
	const front = seen.results.filter((r) => !beaten(r));
	assert.equal(
		title(),
		tr('layout_analysis.answer.front', { k: front.length, n: seen.results.length })
	);
	for (const r of front) {
		assert.ok(drawing().includes(r.layout.name), r.layout.name);
		assert.ok(drawing().includes(written(r.metrics.sfb, digits('sfb'))), r.layout.name);
	}
}

async function duelAnswer(page, seen) {
	const { title } = readers(page);
	const name = seen.results[0].layout.name;
	await page.openView('duel');
	const other = seen.results.find((r) => r.layout.id === page.$('la-frame-comp').value);
	const rows = page.all('#la-frame-diff-table tbody tr');
	const verdicts = rows.map((tr) => tr.querySelector('.la-delta').textContent);
	const count = (key) => verdicts.filter((v) => v.includes(tr(key))).length;
	const better = count('layout_analysis.details.verdict_better');
	const worse = count('layout_analysis.details.verdict_worse');
	const same = count('layout_analysis.details.verdict_same');
	assert.ok(better > 0 && worse > 0);
	assert.equal(
		title(),
		tr(`layout_analysis.answer.${better === worse ? 'duel_level' : 'duel'}`, {
			a: name,
			b: other.layout.name,
			k: better,
			n: better + worse + same
		})
	);
}

async function ownAnswer(page, seen) {
	const { title, drawing } = readers(page);
	const name = seen.results[0].layout.name;
	// The visitor's measures the engine cannot read are left out.
	await page.openView('custom');
	assert.match(title(), /^Same: [\d.]+\s?%\s*on\s/);
	assert.ok(title().endsWith(`on ${name}.`), title());
	assert.ok(!drawing().includes('Broken'));
	assert.ok(drawing().includes('Same'));
	const own = title();
	page.$('la-frame-main').value = seen.results[1].layout.id;
	await page.fire('la-frame-main', 'change');
	assert.notEqual(title(), own);
}

async function detailsAnswer(page, seen) {
	const E = read('LAYOUT_ANALYSIS');
	const { note } = readers(page);
	await page.openView('details');
	const standing = E.standing(seen.results, seen.results[1].layout.id);
	const [strong] = Object.entries(standing)
		.filter(([, s]) => s.others > 0)
		.sort((a, b) => b[1].beats / b[1].others - a[1].beats / a[1].others);
	assert.equal(
		note(),
		tr('layout_analysis.answer.strong', { metric: tr(`layout_analysis.metric.${strong[0]}`) })
	);
}

async function searchCount(page) {
	// The measure search counts what it finds and leads to its view.
	const search = page.$('measure_search');
	search.value = tr('layout_analysis.metric.sfb');
	await page.fire(search, 'input');
	const results = page.all('#measure_search_results button');
	assert.ok(results.length > 0);
	assert.equal(
		page.text('measure_search_status'),
		tr('ui_typing.page_found', { count: results.length })
	);
	search.value = 'zzzz';
	await page.fire(search, 'input');
	assert.equal(page.text('measure_search_status'), tr('ui_typing.page_found', { count: 0 }));
}

async function analysersAnswer(page) {
	const { title } = readers(page);
	// The other analysers answer once they have scored.
	const generic = tr('layout_analysis.analysers.title');
	await page.openView('analysers');
	assert.equal(title(), generic);
	// The view reports itself on screen: its scoring starts.
	for (const { kind, observer } of page.observers)
		if (kind === 'IntersectionObserver') observer.callback([{ isIntersecting: true }]);
	for (let i = 0; i < 400 && title() === generic; i++) await wait();
	assert.notEqual(title(), generic);
	assert.match(title().replace(/\s+/g, ' '), /: first for \d+ of \d+ analysers\.$/);
}

async function answers() {
	const metric = (id, name, query) => ({ id, name, window: 'bigram', query });
	const page = await open({
		saved: {
			selected: ['bepo', 'ergol', own.id],
			heats: { count: 2 },
			userMetrics: [metric('m1', 'Broken', 'nonsense <'), metric('m2', 'Same', 'same_finger')]
		}
	});
	page.api.addLayouts([copyOf('neo2_new', 'neo2_new', 'Neo')]);
	await page.settle();
	const seen = watch(page);
	await typingAnswer(page, seen);
	await heatmapAnswers(page, seen);
	await traceAnswer(page, seen);
	await paretoAnswer(page, seen);
	await duelAnswer(page, seen);
	await ownAnswer(page, seen);
	await detailsAnswer(page, seen);
	await searchCount(page);
	await analysersAnswer(page);
}

/** Filters that keep no layout: the answer says so, not the last status line. */
async function filteredOut() {
	const page = await open();
	page.$('la-row-name').value = 'zzzz';
	await page.fire('la-row-name', 'input');
	assert.notEqual(page.text('la-status'), tr('layout_analysis.status.empty'));
	assert.equal(page.text('answer_title'), tr('layout_analysis.status.empty'));
}

async function statusAnswers() {
	const DATA = read('LAYOUT_ANALYSIS_DATA');
	const corpus = DATA.corpora[DATA.corpora.length - 1];
	delete (window.LAYOUT_ANALYSIS_CORPORA || {})[corpus.id];
	const failed = await open({
		saved: { corpus: corpus.id },
		before: (p) => p.failScripts.add(corpus.script.split('/').pop())
	});
	assert.equal(failed.text('answer_title'), tr('layout_analysis.status.corpus_failed'));

	// A corpus without a word table has no hardest word to show.
	const counts = corpusOf('sample');
	delete counts.tables.words;
	const bare = await open({ host: { corpora: [counts] } });
	await bare.openView('trace');
	assert.equal(bare.text('answer_title'), tr('layout_analysis.answer.follow'));
	const none = corpusOf('sample');
	none.tables.words = {};
	const empty = await open({ host: { corpora: [none] } });
	await empty.openView('trace');
	assert.equal(empty.text('answer_title'), tr('layout_analysis.answer.follow'));
}

async function main() {
	// The first mount loads the page’s scripts, which the corpora are built with.
	await open();
	await answers();
	await statusAnswers();
	await filteredOut();
	console.log('the answers of the mounted comparer: OK');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
