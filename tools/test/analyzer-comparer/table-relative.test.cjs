// tools/test/analyzer-comparer/table-relative.test.cjs

/**
 * ==============================================================================
 * MODULE: The Comparer's Relative View
 * DESCRIPTION:
 * Drives « relative to the reference » on the ranking: QWERTY analysed once on
 * the same text, each difference signed, marked and said in words.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, corpusOf, read } = require('../lib/comparer-mount.cjs');
const {
	S,
	follow,
	tr,
	rowOf,
	rankingHeaders,
	keyOf,
	cellOf,
	info
} = require('./table-helpers.cjs');

/** A page with QWERTY not compared, counting how often it is analysed. */
async function mountRelative() {
	let corpora;
	const ids = ['bepo', 'ergol', 'ergopti'];
	let referenceRuns = 0;
	let restore = () => {};
	const page = await mount({
		saved: { selected: ids, table: { relative: true } },
		before: () => {
			corpora = [corpusOf('sample'), corpusOf('other', 'abracadabra '.repeat(30))];
			globalThis.LAYOUT_ANALYSIS_HOST.corpora = corpora;
			const E = read('LAYOUT_ANALYSIS');
			const analyse = E.analyse;
			restore = () => (E.analyse = analyse);
			E.analyse = (layout, ...rest) => {
				if (layout.id === 'qwerty') referenceRuns++;
				return analyse(layout, ...rest);
			};
		}
	});
	const E = read('LAYOUT_ANALYSIS');
	const seen = follow(page);
	await page.openView('table');
	const qwerty = E.libraryLayouts().find((l) => l.id === 'qwerty');
	const referenceFor = (corpus) => {
		const result = E.analyse(qwerty, corpora[corpus].tables, { keyboard: 'iso' });
		result.score = E.score(result);
		return result;
	};
	return { page, seen, qwerty, referenceFor, runs: () => referenceRuns, restore };
}

/** The box, its label and its help name the reference. */
function relativeControls({ page, qwerty }) {
	const toggle = page.$('la-table-relative');
	assert.equal(toggle.checked, true);
	assert.equal(toggle.disabled, false);
	assert.equal(
		page.$('la-table-relative-label').textContent.trim(),
		S('layout_analysis.table.relative', { layout: qwerty.name })
	);
	const help = page.$('la-table-relative-help');
	assert.equal(help.hidden, false);
	assert.equal(help.textContent, S('layout_analysis.table.relative_help', { layout: qwerty.name }));
}

/** One cell against the engine's difference; returns what it showed. */
function checkCell(cell, key, entry) {
	const E = read('LAYOUT_ANALYSIS');
	const INFO = info();
	const sign = entry.delta > 0 ? '+' : '';
	const value =
		key === 'score'
			? INFO.format(entry.delta, 1)
			: INFO.measure(entry.delta, E.metricDigits(key), INFO.metricUnit(key));
	const mark = { better: '▲', worse: '▼', same: '=' }[entry.verdict];
	const words = mark ? S(`layout_analysis.details.verdict_${entry.verdict}`) : '';
	assert.equal(cell.textContent, `${sign}${value}${mark ? ` ${mark} ${words}` : ''}`, key);
	assert.ok(cell.classList.contains('la-delta'));
	const spans = cell.querySelectorAll('span');
	if (mark) {
		assert.equal(spans[0].className, `la-verdict la-verdict-${entry.verdict}`);
		assert.equal(spans[0].getAttribute('aria-hidden'), 'true');
		assert.equal(spans[1].className, 'la-sr-only');
	} else assert.equal(spans.length, 0);
	return entry.verdict + Math.sign(entry.delta);
}

/** Every score and metric as its difference to the reference. */
function checkDeltas(page, results, reference) {
	const E = read('LAYOUT_ANALYSIS');
	const shown = new Set();
	for (const result of results) {
		const row = rowOf(page, result.layout.name);
		const diff = E.diff(result, reference);
		for (const key of rankingHeaders(page).map(keyOf).slice(2)) {
			const entry = key === 'score' ? diff.score : diff.metrics[key];
			shown.add(checkCell(cellOf(page, row, key), key, entry));
		}
		// The rank stays an ordinal, and a difference has no percentile.
		assert.equal(cellOf(page, row, 'rank').textContent, String(result.rank));
	}
	return shown;
}

/** The reference is analysed once, however often the table is drawn. */
async function deltasOnce({ page, seen, referenceFor, runs }) {
	const verdicts = checkDeltas(page, seen.results, referenceFor(0));
	for (const wanted of ['better1', 'better-1', 'worse1', 'worse-1', 'same0', 'none1'])
		assert.ok(verdicts.has(wanted), `the data shows no ${wanted}`);
	assert.equal(runs(), 2, 'one analysis by the page, one by this test');

	// Drawn again, the reference is not analysed again.
	await page.press('la-table-fold');
	assert.equal(runs(), 2);
}

/** New weights score it again; a new text analyses it again. */
async function referenceFollows({ page, seen, referenceFor }) {
	const E = read('LAYOUT_ANALYSIS');
	const INFO = info();
	// New weights score it again; a new text analyses it again.
	const weight = page.one('#la-weight-list input');
	await page.choose(weight, String(Number(weight.value) * 3 + 1));
	const weights = page.saved().weights;
	const rescored = referenceFor(0);
	rescored.score = E.score(rescored, weights, page.saved().floors, page.saved().grades);
	const drawn = E.diff(seen.results[0], rescored).score.delta;
	const scoreCell = () => cellOf(page, rowOf(page, seen.results[0].layout.name), 'score');
	assert.ok(
		scoreCell().textContent.startsWith(`${drawn > 0 ? '+' : ''}${INFO.format(drawn, 1)}`),
		scoreCell().textContent
	);
	await page.choose('la-corpus', 'other');
	const other = referenceFor(1);
	other.score = E.score(other, weights, page.saved().floors, page.saved().grades);
	const delta = E.diff(seen.results[0], other).metrics.sfb.delta;
	assert.ok(
		cellOf(page, rowOf(page, seen.results[0].layout.name), 'sfb').textContent.startsWith(
			`${delta > 0 ? '+' : ''}${INFO.measure(delta, 2, '%')}`
		)
	);
}

/** Unticked, the values are back; fewer than twenty library layouts: no percentile. */
async function relativeOff({ page, seen }) {
	const INFO = info();
	const help = page.$('la-table-relative-help');
	// Fewer than twenty library layouts: no percentile.
	await page.press('la-table-relative');
	assert.equal(page.saved().table.relative, false);
	assert.equal(help.hidden, true);
	assert.equal(page.$('la-table-relative').checked, false);
	assert.equal(page.all('#la-table .la-pct').length, 0);
	assert.equal(page.all('#la-table .la-delta').length, 0);
	assert.equal(
		cellOf(page, tr(page)[0], 'sfb').textContent,
		INFO.measure(seen.results[0].metrics.sfb, 2, '%')
	);
}

async function relative() {
	const state = await mountRelative();
	relativeControls(state);
	await deltasOnce(state);
	await referenceFollows(state);
	await relativeOff(state);
	state.restore();
}

async function main() {
	await relative();
	console.log('OK analyzer-comparer/table-relative');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
