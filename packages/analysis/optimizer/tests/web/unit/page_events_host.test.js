// packages/analysis/optimizer/tests/web/unit/page_events_host.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Surroundings Tests
 * DESCRIPTION:
 * What reaches the Optimiser from around it: the score settings the Comparer
 * saves, a new language, the layouts open in « Éditer » and the one it hands
 * over. page_events_start.test.js covers the app's corpora and the page's start.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, openPage, said } = require('../support/optimizer_page.js');

const CHOICES = 'ergopti.layout_optimizer.v1';
const COMPARER_SETTINGS = 'ergopti.layout_analysis.v1';
const EDITOR_LAYOUTS = 'ergopti.studio.editor_layouts.v1';
const HANDED = 'ergopti.studio.optimizer_handoff.v1';

const kept = (page) => page.local.json(CHOICES);
const figure = (page) => page.root.querySelector('.answer-figure').textContent.trim();

/** A layout of the editor: bépo under a name of its own. */
const mine = (page) =>
	Object.assign(
		{},
		page.E.libraryLayouts().find((layout) => layout.id === 'bepo'),
		{ id: 'editor_mine', name: 'Mine' }
	);
let listed = null;
/** The editor's list as it is stored for the pages of the site. */
const editorList = () => (listed = listed || JSON.stringify([mine(openPage({ mount: false }))]));

// ====================================
// ======= 1/ Score settings ==========
// ====================================

test('score settings saved in the Comparer are named here and score the start again', async () => {
	const page = openPage();
	await page.clock.advance(100);
	const before = figure(page);
	const weights = () => page.$('lo-settings-list').children[0].textContent;
	const label = said('layout_analysis.weights.title');
	assert.equal(weights(), said('layout_optimizer.settings.default', { label }));
	page.local.setItem(COMPARER_SETTINGS, JSON.stringify({ weights: { sfb: 50 } }));
	page.window.LAYOUT_ANALYSIS_SCORE_SETTINGS.notify();
	assert.equal(weights(), said('layout_optimizer.settings.custom', { label }));
	await page.clock.advance(100);
	assert.notEqual(figure(page), before);
});

// ====================================
// ======= 2/ Language ================
// ====================================

/** Gives the page another language: every sentence as before, marked « fr ». */
function translate(page) {
	const strings = page.window._i18n_strings;
	for (const key of Object.keys(strings))
		if (!key.startsWith('_meta')) strings[key] = `fr ${strings[key]}`;
	page.document.dispatchEvent({ type: 'i18n:applied' });
}

test('a new language is written everywhere, on the chart of a run too', async () => {
	const page = openPage({ workers: true, threads: 2 });
	assert.equal(
		page.$('lo-status').textContent,
		said('layout_optimizer.status.ready', { seconds: 30 })
	);
	page.$('lo-run').click();
	await page.clock.advance(1);
	const { start, tables, analysis } = page.workers[0].sent[0].request;
	const from = page.E.analyse(start, tables, analysis).score.total;
	const progress = { best: from, bestEngine: from, startScore: from, evaluations: 1 };
	Object.assign(progress, { restart: 0, iteration: 1 });
	page.workers[0].onmessage({ data: { type: 'progress', progress, layout: null, change: null } });
	const chartLabel = () => page.$('lo-chart-svg').querySelector('.lo-chart-label').textContent;
	assert.equal(chartLabel(), said('layout_optimizer.result.start'));

	page.$('lo-step-prepare').click();
	translate(page);
	assert.equal(chartLabel(), `fr ${said('layout_optimizer.result.start')}`);
	assert.equal(page.$('lo-undo').textContent, `fr ${said('edit_history.undo')}`);
	assert.equal(page.$('lo-swaps-run').textContent, `fr ${said('layout_analysis.swaps.run')}`);
	assert.equal(
		page.root.querySelector('.answer-title').textContent,
		`fr ${said('layout_optimizer.answer.prepare')}`
	);
});

test('a new language says again how long a search takes, before any', () => {
	const page = openPage();
	translate(page);
	assert.equal(
		page.$('lo-status').textContent,
		`fr ${said('layout_optimizer.status.ready', { seconds: 30 })}`
	);
});

// ====================================
// ======= 3/ The editor ==============
// ====================================

test('the start list follows the layouts open in the editor', () => {
	const page = openPage();
	const files = page.window.LAYOUT_ANALYSIS_FILES;
	const groups = () => page.$('lo-start').children.map((group) => group.label);
	const library = said('layout_optimizer.start.library_group');
	files.publishEditorLayouts([mine(page)]);
	assert.deepEqual(groups(), [said('layout_optimizer.start.editor_group'), library]);
	files.publishEditorLayouts([]);
	assert.deepEqual(groups(), [library]);
});

test('a stored list of the editor that is no list counts as none', () => {
	const page = openPage({ local: { [EDITOR_LAYOUTS]: '{}' } });
	assert.equal(page.$('lo-start').children.length, 1);
});

test('the layout the editor hands over is the start, said in words, without the keys fixed before', () => {
	const page = openPage({
		local: {
			[EDITOR_LAYOUTS]: editorList(),
			[CHOICES]: JSON.stringify({ start: 'colemak', pinnedCodes: ['KeyQ'] })
		},
		session: { [HANDED]: 'editor_mine' }
	});
	const handed = said('layout_optimizer.start.handed', { name: 'Mine' });
	assert.equal(page.$('lo-start').value, 'editor_mine');
	assert.equal(page.$('lo-status').textContent, handed);
	assert.equal(page.session.entries.has(HANDED), false);
	translate(page);
	assert.equal(page.$('lo-status').textContent, `fr ${handed}`);
	assert.deepEqual(kept(page).pinnedCodes, []);
	assert.equal(kept(page).start, 'editor_mine');
});

test('the start in use, handed over again, keeps its fixed keys', () => {
	const page = openPage({
		local: { [CHOICES]: JSON.stringify({ start: 'bepo', pinnedCodes: ['KeyQ'] }) },
		session: { [HANDED]: 'bepo' }
	});
	change(page.$('lo-seed'), '3');
	assert.deepEqual([kept(page).start, kept(page).pinnedCodes], ['bepo', ['KeyQ']]);
});

test('a layout handed over that the editor no longer lists leaves the default start', () => {
	const page = openPage({
		local: { [CHOICES]: JSON.stringify({ start: 'colemak' }) },
		session: { [HANDED]: 'editor_closed' }
	});
	assert.equal(page.$('lo-start').value, 'azerty');
});
