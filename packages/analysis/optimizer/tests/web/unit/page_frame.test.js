// packages/analysis/optimizer/tests/web/unit/page_frame.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page Frame Tests
 * DESCRIPTION:
 * Holds what the page's frame keeps right around a search: the drawings of a
 * view that opens, the start's score measured once the page is idle, and the
 * text and the keyboard shared with the analyser's other tabs (the small swaps
 * are in page_frame_swaps.test.js).
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { startRun } = require('./support/answered_run.js');
const { change, openPage, plain, said, settle } = require('./support/optimizer_page.js');

const LIBRARY = ['azerty', 'qwerty'];
const MEASURE_MS = 100;

const open = (options) => openPage({ workers: true, threads: 2, library: LIBRARY, ...options });

/** The answer of the view on screen: its title, its figure and what the figure is of. */
function answer({ root }) {
	const figure = root.querySelector('.answer-figure');
	return [
		root.querySelector('.answer-title').textContent,
		figure.hidden ? null : figure.querySelector('strong').textContent,
		figure.hidden ? null : figure.querySelector('small').textContent
	];
}
const scoreOf = (name) => said('layout_analysis.answer.score_unit', { a: name });
const NO_FIGURE = [said('layout_optimizer.answer.prepare'), null, null];
// QWERTY reads 100 on every text.
const QWERTY = [said('layout_optimizer.answer.prepare'), '100.0', scoreOf('QWERTY (US)')];

// ============================
// ======= 1/ The views =======
// ============================

test('the page opens on the question its first view answers', () => {
	assert.deepEqual(answer(open()), NO_FIGURE);
});

test('the page’s own tab brings its first view back, the others leave the page', () => {
	const asked = [];
	const page = open({ host: { openAnalyser: ({ view }) => asked.push(view) } });
	const here = () =>
		page
			.$('lo-tabs')
			.querySelectorAll('button')
			.filter((button) => button.getAttribute('aria-current') === 'page')
			.map((button) => button.id);
	page.$('lo-step-swaps').click();
	assert.deepEqual(here(), ['lo-group-optimize']);
	page.$('lo-group-optimize').click();
	assert.equal(page.$('lo-view_prepare').hidden, false);
	assert.deepEqual(asked, []);
	page.$('lo-group-ranking').click();
	assert.deepEqual(asked, ['overview']);
});

test('the chart follows its box when its view opens again, and rests while hidden', async () => {
	const page = open();
	const drawn = () => page.$('lo-chart-svg').getAttribute('viewBox');
	page.$('lo-step-result').click();
	assert.equal(drawn(), null);
	assert.equal(page.$('lo-chart-summary').textContent, '');
	page.document.boxWidth = 684;
	await startRun(page);
	page.report(100, 10);
	assert.equal(drawn(), '0 0 684 240');
	page.document.boxWidth = 500;
	page.$('lo-step-others').click();
	assert.equal(drawn(), '0 0 684 240');
	page.$('lo-step-result').click();
	assert.equal(drawn(), '0 0 500 240');
});

test('a layout edited meanwhile is on the start board when its view opens again', () => {
	const edited = (first) => [
		{ id: 'editor_1', name: 'Mine', rows: { KeyQ: [first, null, null, null] } }
	];
	const page = open();
	const { publishEditorLayouts } = page.window.LAYOUT_ANALYSIS_FILES;
	publishEditorLayouts(edited('a'));
	change(page.$('lo-start'), 'editor_1');
	const key = () =>
		page
			.$('lo-pin-board')
			.querySelector('[data-code="KeyQ"] [role="button"]')
			.getAttribute('aria-label')
			.split(',')[0];
	assert.equal(key(), 'a');
	page.$('lo-step-swaps').click();
	publishEditorLayouts(edited('b'));
	page.$('lo-step-prepare').click();
	assert.equal(key(), 'b');
});

// ============================
// ======= 2/ The start's score
// ============================

test('the start is scored once the page is idle, and again when it changes', async () => {
	const page = open();
	await page.clock.advance(MEASURE_MS - 1);
	assert.deepEqual(answer(page), NO_FIGURE);
	await page.clock.advance(1);
	const [, figure, name] = answer(page);
	assert.match(figure, /^\d+\.\d$/);
	assert.equal(name, scoreOf('AZERTY (FR)'));
	change(page.$('lo-start'), 'qwerty');
	await page.clock.advance(MEASURE_MS);
	assert.deepEqual(answer(page), QWERTY);
});

test('a start changed during a run loses the figure of the one before', async () => {
	const page = open();
	await page.clock.advance(MEASURE_MS);
	assert.notEqual(answer(page)[1], null);
	await startRun(page);
	change(page.$('lo-start'), 'qwerty');
	await page.clock.advance(MEASURE_MS);
	page.$('lo-step-prepare').click();
	assert.deepEqual(answer(page), NO_FIGURE);
});

/** A page whose texts, but the one named, load when the test says so. */
function openSlow(ready) {
	const waiting = [];
	const page = open({
		before: (window) => {
			const { [ready]: tables } = window.LAYOUT_ANALYSIS_CORPORA;
			window.LAYOUT_ANALYSIS_CORPORA = { [ready]: tables };
			window.LAYOUT_ANALYSIS_HOST = {
				loadCorpus: (id) =>
					new Promise((resolve) => {
						waiting.push(() => {
							window.LAYOUT_ANALYSIS_CORPORA[id] = tables;
							resolve();
						});
					})
			};
		}
	});
	return { page, waiting };
}

test('a text that loads late never replaces the score of the choice made since', async () => {
	const { page, waiting } = openSlow('fr_nemolivier');
	await page.clock.advance(MEASURE_MS);
	assert.equal(waiting.length, 1);
	page.$('lo-start').value = 'qwerty';
	change(page.$('lo-corpus'), 'fr_nemolivier');
	await page.clock.advance(MEASURE_MS);
	assert.deepEqual(answer(page), QWERTY);
	change(page.$('lo-start'), 'azerty');
	waiting[0]();
	await settle();
	// The late text scores AZERTY, a choice whose own measure has not run yet.
	assert.deepEqual(answer(page), QWERTY);
});

test('a text that loads once a run has started is not scored beside it', async () => {
	const { page, waiting } = openSlow('fr_nemolivier');
	await page.clock.advance(MEASURE_MS);
	page.$('lo-run').click();
	await page.clock.advance(0);
	assert.equal(waiting.length, 2);
	waiting[1]();
	await settle();
	assert.equal(page.workers.length, 1);
	waiting[0]();
	await settle();
	page.$('lo-step-prepare').click();
	assert.deepEqual(answer(page), NO_FIGURE);
});

test('the reader’s own text, not given yet, is no error: only the console says why', async () => {
	const page = open();
	change(page.$('lo-corpus'), 'custom');
	await page.clock.advance(MEASURE_MS);
	assert.deepEqual(plain(page.logs), {
		error: [],
		warn: [['[layout_optimizer] the start layout has no score yet:', 'no text']]
	});
	assert.deepEqual(answer(page), NO_FIGURE);
});

test('a choice changed at once, or a page that runs, is not measured', async () => {
	const page = open();
	const corpus = page.$('lo-corpus').value;
	change(page.$('lo-corpus'), 'custom');
	change(page.$('lo-corpus'), corpus);
	await page.clock.advance(MEASURE_MS);
	assert.deepEqual(page.logs.warn, []);
	await startRun(page);
	change(page.$('lo-corpus'), 'custom');
	await page.clock.advance(MEASURE_MS);
	assert.deepEqual(page.logs.warn, []);
});

test('a library without the default start has nothing to score, and says no error', async () => {
	const page = open({ library: ['bepo', 'qwerty'] });
	await page.clock.advance(MEASURE_MS);
	assert.deepEqual(answer(page), NO_FIGURE);
	assert.deepEqual(page.logs.warn, []);
});

// ============================
// ======= 3/ The other tabs ==
// ============================

test('a tab of the Comparer opens on the text and the keyboard chosen here', () => {
	const asked = [];
	const page = open({ host: { openAnalyser: (shared) => asked.push(plain(shared)) } });
	change(page.$('lo-corpus'), 'fr_nemolivier');
	change(page.$('lo-keyboard'), 'ansi');
	page.$('lo-group-duel').click();
	assert.deepEqual(asked, [{ view: 'duel', corpus: 'fr_nemolivier', keyboard: 'ansi' }]);
});

test('on the site that tab leaves the choice for the Comparer’s page', () => {
	const page = open({ framed: true });
	change(page.$('lo-keyboard'), 'ansi');
	page.$('lo-group-ranking').click();
	const { LAYOUT_ANALYSIS_SHARED_VIEW: views, LAYOUT_ANALYSIS_FILES: files } = page.window;
	assert.deepEqual(plain(views.take('comparer')), {
		view: 'overview',
		corpus: page.$('lo-corpus').value,
		keyboard: 'ansi'
	});
	assert.equal(page.posted.at(-1).message.type, files.OPEN_COMPARER_MESSAGE);
});

test('the page takes the text and the keyboard the Comparer was on', () => {
	const shared = { corpus: 'fr_nemolivier', keyboard: 'ansi' };
	const page = open({
		// The Comparer's own tab of the Optimiser, clicked before this page opens.
		before: (window) => {
			const comparer = window.document.createElement('div');
			comparer.innerHTML = '<button data-go="prepare"></button>';
			window.LAYOUT_ANALYSIS_SHARED_VIEW.wire(comparer, 'optimizer', () => shared);
			comparer.querySelector('button').click();
		}
	});
	const chosen = () => [page.$('lo-corpus').value, page.$('lo-keyboard').value];
	assert.deepEqual(chosen(), ['fr_nemolivier', 'ansi']);
	page.api.useShared({ view: 'prepare', corpus: 'fr_swann', keyboard: 'iso' });
	assert.deepEqual(chosen(), ['fr_swann', 'iso']);
});
