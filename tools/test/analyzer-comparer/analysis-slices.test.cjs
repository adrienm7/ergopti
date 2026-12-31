// tools/test/analyzer-comparer/analysis-slices.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Scoring Slices Gate
 * DESCRIPTION:
 * What the Comparer says and shows while it scores: the count of layouts done,
 * the best so far, the final status and the collapsed list's summary, and a
 * comparison a newer one replaces.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf, read } = require('../lib/comparer-mount.cjs');
const h = require('./analysis-helpers.cjs');

const say = h.stringsOf('en');
const EIGHT = ['qwerty', 'azerty', 'bepo', 'ergol', 'aptv4', 'colemak', 'dvorak', 'canary'];
const LIBRARY = [...EIGHT, 'engram', 'aptv3'];
const CHART_MS = 110;

const chartNames = (page) => Array.from(page.all('#la-chart tr'), (row) => row.title.split(':')[0]);
const scoring = (done, count) => say('status.scoring', { done, count });
const otherFormat = (page) =>
	read('LAYOUT_ANALYSIS')
		.keyboardFormats()
		.find((f) => f.id !== page.$('la-format').value).id;

/** Mounts eight layouts, each worth one slice, keeping the first turns' status. */
async function firstComparison() {
	const hosted = [];
	const said = [];
	h.page_.layoutCost = 100;
	const page = await mount({
		saved: { selected: EIGHT, plus: ['bepo'] },
		host: { corpora: hosted },
		before: (p) => {
			// The engine exists once the page's scripts are loaded.
			hosted.push(corpusOf('sample'));
			h.harness(LIBRARY);
			h.page_.onTurn = () => {
				said.push(p.document.getElementById('la-status').textContent);
				return h.originals.turn.nextTask();
			};
		}
	});
	h.page_.onTurn = null;
	const { totalChars } = read('LAYOUT_ANALYSIS').prepareNgrams(hosted[0].tables);
	return { page, said, chars: window.LAYOUT_ANALYSIS_INFO.format(totalChars, 0) };
}

/** The status at each turn: one before the first slice, one after each, one before the last drawing. */
function statuses(slices, count) {
	const said = slices.map((done) => scoring(done, count));
	return [say('status.loading'), ...said, said.at(-1)];
}

function checkFirst({ page, said, chars }) {
	assert.deepEqual(said, statuses([1, 2, 3, 4, 5, 6, 7], 8));
	assert.equal(page.text('la-status'), say('status.ready', { count: 8, chars, ms: 800 }));
	assert.deepEqual(h.busy(page), ['false', false]);
	// A corpus of one text has no « + » layout, whatever is ticked.
	assert.equal(page.all('#la-chart tr').length, 8);
	assert.equal(page.text('la-table-count'), say('table.count', { shown: 8, total: 8 }));
}

/** Eight names are all listed; from nine on, the rest is counted. */
async function checkSummary(page) {
	const names = (ids) => LIBRARY.filter((id) => ids.includes(id)).map((id) => h.libraryOf(id).name);
	const listed = (ids) =>
		read('LAYOUT_ANALYSIS')
			.libraryLayouts()
			.filter((l) => ids.includes(l.id))
			.map((l) => l.name);
	assert.equal(names(EIGHT).length, 8);
	assert.equal(
		page.text('la-layouts-summary'),
		say('layouts.summary', { count: 8, names: listed(EIGHT).join(', ') })
	);
	await h.tick(page, 'engram', true);
	const nine = listed([...EIGHT, 'engram']);
	assert.equal(
		page.text('la-layouts-summary'),
		say('layouts.summary_more', { count: 9, names: nine.slice(0, 8).join(', '), more: 1 })
	);
	await h.tick(page, 'aptv3', true);
}

/** Keeps what the page shows at each turn of a comparison. */
function watch(page) {
	const snapshots = [];
	h.page_.onTurn = () => {
		snapshots.push({
			status: page.text('la-status'),
			chart: chartNames(page),
			leaders: page.all('#la-leaders .la-leader').length,
			answer: page.one('.answer').textContent,
			busy: h.busy(page)
		});
		return h.originals.turn.nextTask();
	};
	return snapshots;
}

/** Makes each drawing of the chart take time and counts the drawings. */
function timedChart(page) {
	const chart = page.$('la-chart');
	const replace = chart.replaceChildren.bind(chart);
	const drawn = { count: 0, cost: CHART_MS };
	chart.replaceChildren = (...nodes) => {
		drawn.count++;
		h.page_.time += drawn.cost;
		replace(...nodes);
	};
	return drawn;
}

/**
 * Ten layouts of 100 ms and a chart of 110 ms: the best so far is drawn at the
 * fourth (400 ms) and then only once four times its cost has passed.
 */
async function checkBestSoFar(page, seen, chars) {
	// Empty the chart first: an empty corpus compares nothing.
	await page.choose('la-corpus', 'custom');
	assert.equal(seen.calls, 1, 'an empty comparison tells the extra views nothing');
	const snapshots = watch(page);
	h.page_.time = 5000;
	await page.choose('la-corpus', 'sample');
	assert.deepEqual(
		snapshots.map((s) => s.status),
		statuses([1, 2, 3, 4, 5, 6, 7, 8, 9], 10)
	);
	assert.deepEqual(
		snapshots.map((s) => s.chart.length),
		[0, 0, 0, 0, 4, 4, 4, 4, 4, 9, 9]
	);
	assert.deepEqual(
		snapshots.map((s) => s.leaders > 0),
		snapshots.map((s) => s.chart.length > 0)
	);
	assert.ok(snapshots.every((s) => s.busy[0] === 'true' && s.busy[1]));
	checkPartialOrder(snapshots[4], seen);
	// The extra views are told once, with the status of the last slice (nothing
	// says « Loading » again).
	assert.equal(seen.calls, 2);
	assert.equal(seen.status, scoring(9, 10));
	assert.equal(page.text('la-status'), say('status.ready', { count: 10, chars, ms: '1,220' }));
}

/** The best so far keeps the ranking's order, and the answer names its first. */
function checkPartialOrder(snapshot, seen) {
	const { layouts, keyboard } = seen.context;
	const firstFour = [...layouts.keys()].slice(0, 4);
	const ranked = seen.results.filter((r) => firstFour.includes(r.layout.id));
	assert.deepEqual(
		snapshot.chart,
		ranked.map((r) => r.layout.name)
	);
	assert.ok(snapshot.answer.includes(ranked[0].layout.name), snapshot.answer);
	assert.deepEqual([...layouts.keys()].sort(), [...LIBRARY].sort());
	assert.equal(layouts.get('bepo').name, 'bépo');
	assert.equal(keyboard, 'iso');
}

/** Another view on screen: nothing is drawn under it until the end. */
async function checkHiddenOverview(page, drawn) {
	await page.openView('table');
	await page.choose('la-corpus', 'custom');
	const snapshots = watch(page);
	drawn.count = 0;
	let during = null;
	const watched = h.page_.onTurn;
	h.page_.onTurn = () => {
		during = drawn.count;
		return watched();
	};
	await page.choose('la-corpus', 'sample');
	assert.equal(snapshots.length, 11);
	assert.equal(during, 0);
	await page.openView('overview');
}

/** A slice scores four layouts at most when they cost no time. */
async function checkFreeSlices(page) {
	h.page_.layoutCost = 0;
	const snapshots = watch(page);
	await page.api.setFormat(otherFormat(page));
	await page.settle();
	assert.deepEqual(
		snapshots.map((s) => s.status),
		statuses([4, 8], 10)
	);
}

/** A newer comparison ends the older one where it stands. */
async function checkReplaced(page, seen) {
	h.page_.layoutCost = 100;
	const held = [];
	h.page_.onTurn = () => new Promise((resolve) => held.push(resolve));
	const calls = seen.calls;
	page.api.setFormat(otherFormat(page));
	await h.turns(2);
	page.api.setFormat(otherFormat(page));
	await h.turns(2);
	assert.equal(held.length, 2);
	h.page_.analysed = [];
	held.shift()();
	await h.turns(2);
	assert.deepEqual(h.page_.analysed, [], 'the replaced comparison scores nothing more');
	assert.equal(held.length, 1, 'only the newer comparison waits for a turn');
	assert.deepEqual(h.busy(page), ['true', true]);
	// A third one replaces the newer, which is left waiting.
	h.page_.onTurn = null;
	page.api.setFormat(otherFormat(page));
	await page.settle();
	assert.equal(seen.calls, calls + 1);
}

async function main() {
	const first = await firstComparison();
	const { page, chars } = first;
	checkFirst(first);
	await checkSummary(page);
	const drawn = timedChart(page);
	const seen = h.follow(page);
	await checkBestSoFar(page, seen, chars);
	await checkHiddenOverview(page, drawn);
	await checkFreeSlices(page);
	await checkReplaced(page, seen);
	console.log('OK: the Comparer says and shows each slice of a comparison.');
	process.exit(0);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
