// tools/test/analyzer-formats/analysis_panel.ranking.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysis Panel Ranking Test
 * DESCRIPTION:
 * The library ranking behind the edited layout's place: ranked once per corpus
 * and settings, or read from the site's published ranking, in slices the page
 * answers between, and dropped or resumed when the reader moves on. The other
 * analysers' scores follow the same rule.
 *
 * FEATURES & RATIONALE:
 * 1. The page's clock is made to run fast, so every item is a slice of its own
 *    and a test can act between two.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { studio } = require('./analysis_panel.page.cjs');

const plain = (value) => JSON.parse(JSON.stringify(value));
const SETTINGS = 'ergopti.layout_analysis.v1';

/** A panel whose ranked layouts and analyser scores are counted. */
function opened(options = {}) {
	const page = studio(options);
	let clock = 0;
	page.context.performance = { now: () => (clock += 100) };
	const counts = { ranked: [], analysers: [] };
	const ranking = page.context.LAYOUT_ANALYSIS_RANKING;
	page.context.LAYOUT_ANALYSIS_RANKING = {
		...ranking,
		scoreOf: (layout, tables, opts) => {
			counts.ranked.push({ id: layout.id, opts });
			return ranking.scoreOf(layout, tables, opts);
		}
	};
	const scores = page.context.LAYOUT_ANALYSER_SCORES;
	page.context.LAYOUT_ANALYSER_SCORES = {
		...scores,
		score: (...args) => {
			counts.analysers.push(args[0]);
			return scores.score(...args);
		}
	};
	const panel = page.create();
	const told = [];
	panel.onResult((result) => told.push(result && plain(result)));
	const $ = (selector) => panel.node.querySelector(selector);
	const show = async (doc, lineage = 'a') => {
		panel.update(doc, lineage);
		await page.settle();
	};
	const headline = () => $('.la-panel-score').textContent;
	/** Steps until a condition holds. */
	const until = async (done) => {
		while (!done()) assert.ok(await page.step(), 'the page ran out of work');
		await new Promise((resolve) => setImmediate(resolve));
	};
	return { page, panel, counts, told, $, show, headline, until };
}

// =======================================
// ======= 1/ Ranked once ================
// =======================================

async function once() {
	const ui = opened();
	const { page, counts, show, headline, until, panel } = ui;
	panel.update(page.documentOf(), 'a');
	await until(() => headline() !== '');
	assert.equal(headline(), page.strings['layout_analysis.panel.ranking']);
	await page.settle();
	assert.match(headline(), /of 4/);
	assert.deepEqual(counts.ranked.map((r) => r.id).sort(), ['azerty', 'colemak_dh', 'qwerty']);
	assert.equal(counts.ranked[0].opts.keyboard, 'iso');
	assert.equal(counts.ranked[0].opts.format, page.E.defaultKeyboardFormat());
	assert.ok(counts.ranked[0].opts.weights);
	// An edit keeps the ranking: the edited layout is not in it.
	const seen = [];
	await show(page.documentOf('azerty'));
	panel.update(page.documentOf('colemak_dh'), 'a');
	await until(() => ui.told.length === 3 || !seen.push(headline()));
	assert.ok(!seen.includes(page.strings['layout_analysis.panel.ranking']));
	assert.equal(counts.ranked.length, 3);
}

/** Ranking stopped by an edit goes on from where it was. */
async function resumed() {
	const ui = opened();
	const { page, counts, headline, until, panel, told } = ui;
	panel.update(page.documentOf(), 'a');
	await until(() => counts.ranked.length === 1);
	// The edit's run starts while the first one still ranks.
	panel.update(page.documentOf('azerty'), 'a');
	await page.pauseEnds();
	await page.settle();
	assert.equal(counts.ranked.length, 3, 'no layout scored twice');
	assert.equal(told.length, 1, 'the run left behind draws nothing');
	assert.match(headline(), /of 4/);
}

/** A panel folded while it ranks stops there. */
async function folded() {
	const ui = opened();
	const { page, counts, until, panel, told } = ui;
	panel.update(page.documentOf(), 'a');
	await until(() => counts.ranked.length === 1);
	panel.node.open = false;
	await page.settle();
	assert.equal(counts.ranked.length, 1);
	assert.deepEqual(
		told.filter((result) => result),
		[]
	);
}

/** Settings saved while it ranks: what is shown is analysed again. */
async function changedMeanwhile() {
	const ui = opened();
	const { page, counts, until, panel, told, headline } = ui;
	panel.update(page.documentOf(), 'a');
	await until(() => counts.ranked.length === 1);
	page.storage.setItem(SETTINGS, JSON.stringify({ weights: { sfb: 40 } }));
	await page.settle();
	assert.equal(told.length, 1, 'only the analysis of the new settings is shown');
	assert.match(headline(), /of 4/);
	assert.equal(counts.ranked.length, 6, 'ranked again under the new weights');
	assert.equal(counts.ranked.at(-1).opts.weights.sfb, 40);
}

/** What an analysis fills says it is on its way, from the change to the drawing. */
async function busy() {
	const { page, counts, until, panel, told, $, show } = opened();
	const parts = ['.la-panel-metrics', '.la-panel-ngrams-box', '.la-panel-analysers'];
	const isBusy = () => {
		const said = parts.map((part) => $(part).closest('[aria-busy]').getAttribute('aria-busy'));
		assert.equal(new Set(said).size, 1, 'every part says the same');
		return said[0] === 'true';
	};
	panel.update(page.documentOf(), 'a');
	assert.ok(isBusy(), 'during the pause');
	await until(() => counts.ranked.length === 1);
	assert.ok(isBusy(), 'while the library is ranked');
	assert.equal($('.la-panel-score').closest('[aria-busy]'), null, 'what is going on is read');
	// The run an edit leaves behind ends before the edit's own.
	panel.update(page.documentOf('azerty'), 'a');
	await until(() => told.length === 1 || !assert.ok(isBusy(), 'until the last run draws'));
	await page.settle();
	assert.ok(!isBusy(), 'drawn');
	await show(page.documentOf('azerty'));
	assert.ok(!isBusy(), 'the same analysis again changes nothing');
	panel.update(page.documentOf('colemak_dh'), 'a');
	panel.node.open = false;
	await page.settle();
	assert.ok(!isBusy(), 'a folded panel awaits nothing');
	panel.update(page.documentOf(), 'a');
	assert.ok(!isBusy(), 'nor does an edit under it');
}

// ===============================================
// ======= 2/ The published ranking ==============
// ===============================================

async function published() {
	// Percentiles need twenty references: the whole library, scored by the site.
	const ui = opened({ wholeLibrary: true });
	const { page, counts, show, headline, panel } = ui;
	const E = page.E;
	const size = E.libraryLayouts().length;
	const ids = [...page.module().PANEL_METRICS];
	const asked = [];
	// Every score beats any real one; the metrics spread from 0 upwards, and the
	// first five columns are incomplete layouts, no percentile reference.
	const columns = Array.from({ length: size }, (_, at) => ({
		incomplete: at < 5,
		score: { total: 1e9 },
		metrics: Object.fromEntries(ids.map((id) => [id, at]))
	}));
	page.context.LAYOUT_ANALYSIS_PUBLISHED_RANKING = {
		publishedFor: async (key) => {
			asked.push(key);
			return columns;
		}
	};
	await show(page.documentOf());
	assert.equal(asked.length, 1);
	assert.equal(counts.ranked.length, 0, 'the published scores are taken');
	const complete = size - 5;
	const t = page.get('LAYOUT_ANALYSIS_INFO').t;
	const INFO = page.get('LAYOUT_ANALYSIS_INFO');
	// The incomplete columns rank after the edited layout, the complete before it.
	assert.equal(
		headline(),
		t('layout_analysis.panel.score', {
			score: INFO.format(ui.told.at(-1).score, 1),
			rank: complete + 1,
			count: size + 1
		})
	);
	const layout = page.module().layoutFromEditorDoc(page.documentOf());
	const settings = page.get('LAYOUT_ANALYSIS_SCORE_SETTINGS').analysisOptions('iso');
	const result = E.analyse(layout, E.prepareNgrams(page.context.LAYOUT_ANALYSIS_CORPORA.alpha), {
		keyboard: 'iso',
		format: E.defaultKeyboardFormat(),
		...settings
	});
	let shown = 0;
	for (const id of ids) {
		const standing = E.percentiles(
			id,
			columns.slice(5).map((column) => column.metrics[id])
		)(result.metrics[id]);
		const cell = panel.node.querySelector(`tr[data-metric="${id}"] .la-panel-pct`);
		if (!standing) {
			assert.equal(cell.textContent, '', id);
			continue;
		}
		shown++;
		assert.equal(standing.count, complete);
		const expected = INFO.percentile(page.strings[`layout_analysis.metric.${id}`], standing);
		const chip = cell.querySelector('button');
		assert.equal(chip.textContent, expected.textContent, id);
		assert.equal(chip.getAttribute('aria-label'), expected.getAttribute('aria-label'), id);
	}
	assert.ok(shown > 10);
}

/** A published ranking arriving too late is not used by the run left behind. */
async function publishedLate() {
	const ui = opened();
	const { page, counts, until, panel, headline } = ui;
	let answer;
	page.context.LAYOUT_ANALYSIS_PUBLISHED_RANKING = {
		publishedFor: () => new Promise((resolve) => (answer = resolve))
	};
	panel.update(page.documentOf(), 'a');
	await until(() => answer);
	panel.node.open = false;
	answer(null);
	await page.settle();
	assert.equal(counts.ranked.length, 0, 'folded: nothing more is scored');
	assert.equal(headline(), page.strings['layout_analysis.panel.ranking']);
}

/** Imported layouts are no percentile references, however many are ticked. */
async function references() {
	const ui = opened({
		stored: { 'ergopti.layout_analysis.panel.v1': { rank: 'selection' } }
	});
	const { page, show } = ui;
	const azerty = page.E.libraryLayouts().find((layout) => layout.id === 'azerty');
	const imported = Array.from({ length: page.E.PERCENTILE_MIN_REFERENCES }, (_, at) => ({
		...azerty,
		id: `own${at}`,
		name: `Own ${at}`
	}));
	page.storage.setItem(
		SETTINGS,
		JSON.stringify({ selected: imported.map((layout) => layout.id), imported })
	);
	await show(page.documentOf());
	assert.equal(ui.told.at(-1).count, imported.length + 1);
	assert.equal(page.E.PERCENTILE_MIN_REFERENCES, 20);
	for (const cell of ui.panel.node.querySelectorAll('.la-panel-pct'))
		assert.equal(cell.textContent, '', 'an imported layout is no reference');
}

// ===============================================
// ======= 3/ The other analysers ================
// ===============================================

async function analysers() {
	const ui = opened();
	const { page, counts, until, panel } = ui;
	const count = page.get('LAYOUT_ANALYSER_SCORES').analysers().length;
	const cells = () =>
		panel.node
			.querySelectorAll('.la-panel-analysers td')
			.slice(1)
			.map((td) => td.textContent);
	panel.update(page.documentOf(), 'a');
	await until(() => ui.told.length === 1);
	assert.equal(counts.analysers.length, 0, 'the panel is drawn before they are scored');
	assert.deepEqual([...new Set(cells())], ['…']);
	await until(() => counts.analysers.length === 1);
	// A newer analysis drops the rest of the earlier one's.
	panel.update(page.documentOf('azerty'), 'a');
	await page.pauseEnds();
	await page.settle();
	assert.equal(counts.analysers.length, 1 + 2 * count);
	assert.ok(!cells().includes('…'));

	// The same document rendered again leaves the pending scores arriving.
	panel.update(page.documentOf('colemak_dh'), 'a');
	counts.analysers.length = 0;
	await until(() => counts.analysers.length === 1);
	panel.update(page.documentOf('colemak_dh'), 'a');
	await page.pauseEnds();
	await page.settle();
	assert.equal(counts.analysers.length, 2 * count);
	assert.ok(!cells().includes('…'));
}

module.exports = async () => {
	await once();
	await resumed();
	await folded();
	await changedMeanwhile();
	await busy();
	await published();
	await publishedLate();
	await references();
	await analysers();
};
