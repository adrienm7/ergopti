// packages/analysis/optimizer/tests/web/unit/page_mount_run.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser First Run Tests
 * DESCRIPTION:
 * The defaults of the Optimiser, read where they matter: in what a new page
 * posts to its worker and in what it draws from the answer. Then the sentences
 * of the errors a run can end on, one for each stage and each origin.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { openPage, plain, said } = require('../support/optimizer_page.js');

const SVG = 'http://www.w3.org/2000/svg';
const POINTS = said('layout_analysis.unit.points');

let started = null;
/** One new page whose only worker has just been sent a run; its tests follow that run in order. */
async function firstRun() {
	if (started) return started;
	started = openPage({ workers: true, threads: 2 });
	started.$('lo-run').click();
	await started.clock.advance(1);
	return started;
}

/** The run a worker was sent. */
const requestOf = (page) => page.workers[0].sent[0].request;

/** The start layout with its Q and W keys exchanged, as a search would report it. */
function swapped(page) {
	const { start, identity } = requestOf(page);
	const rows = Object.assign({}, start.rows, { KeyQ: start.rows.KeyW, KeyW: start.rows.KeyQ });
	return Object.assign({}, start, identity, { rows });
}

/** Tells the page the worker's best layout so far, `gain` over the start's total. */
function report(page, gain) {
	const request = requestOf(page);
	const from = page.E.analyse(request.start, request.tables, request.analysis).score.total;
	const progress = { best: from + gain, bestEngine: from + gain, startScore: from };
	Object.assign(progress, { evaluations: 7, restart: 0, iteration: 1 });
	const moved = { share: 0, count: 0, units: [] };
	page.workers[0].onmessage({
		data: { type: 'progress', progress, layout: swapped(page), change: moved }
	});
}

// ====================================
// ======= 1/ What a run starts from ==
// ====================================

test('a run of a new page sends its worker the default search on the start layout', async () => {
	const page = await firstRun();
	assert.equal(page.workers.length, 1);
	assert.equal(page.workers[0].url, 'http://studio.test/ui/layout_optimizer/optimizer_worker.js');
	const { start, tables, analysis, ...search } = requestOf(page);
	assert.equal(start.id, 'azerty');
	assert.deepEqual(tables, plain(page.window.LAYOUT_ANALYSIS_CORPORA.fr_swann));
	assert.deepEqual([analysis.keyboard, analysis.format], ['iso', 'tkl']);
	assert.deepEqual(search, {
		options: {
			pinnedCodes: [],
			qwertyPins: [],
			qwertyShortcuts: [],
			zones: {},
			moveDigits: false,
			digitsOutsideNumberRow: false,
			lettersOnNumberRow: false,
			movePunctuation: false,
			moveSymbols: false,
			altgr: false,
			deadKeyLayer: false,
			maxChanges: null,
			thumbKeys: null
		},
		share: 1,
		seed: 1,
		restarts: 1,
		firstRestart: 0,
		iterations: 4000,
		method: 'late_acceptance',
		startMode: 'layout',
		timeBudgetMs: 30000,
		identity: {
			id: 'azerty_optimized',
			name: said('layout_optimizer.result.name', { name: 'AZERTY (FR)' })
		},
		changeWeight: 0
	});
});

test('a run says its gain with a sign only when it gained', async () => {
	const page = await firstRun();
	assert.equal(page.$('lo-score-gain').value, `0.00\u00a0${POINTS}`);
	report(page, 5);
	assert.match(page.$('lo-score-gain').value, new RegExp(`^\\+\\d+\\.\\d\\d\u00a0${POINTS}$`));
});

test('a run compares its fifteen metrics with the start, in the order of the Comparer', async () => {
	const page = await firstRun();
	const names = page
		.$('lo-metrics')
		.children.concat(page.$('lo-metrics-more').children)
		.map((row) => row.children[0].textContent);
	const metrics = ['sfb', 'sfs', 'lsb', 'scissors', 'redirect', 'roll_in', 'roll_out'];
	metrics.push('alternation', 'home_row', 'distance', 'finger_imbalance', 'hand_imbalance');
	metrics.push('pinky_load', 'shortcut_left', 'simplicity');
	assert.deepEqual(
		names,
		metrics.map((id) => said(`layout_analysis.metric.${id}`))
	);
});

test('the progress chart keeps room for its axes and is drawn as SVG', async () => {
	const page = await firstRun();
	page.clock.now += 2000;
	report(page, 5);
	const chart = page.$('lo-chart-svg');
	const axis = chart.querySelector('.lo-chart-axis');
	const at = (node, names) => names.map((name) => Math.round(Number(node.getAttribute(name))));
	assert.equal(axis.namespaceURI, SVG);
	// A box 1000 px wide and 240 px high, 64 px kept on the left, 20 on the right, 34 below.
	assert.deepEqual(at(axis, ['x1', 'x2', 'y1', 'y2']), [64, 980, 206, 206]);
	// The best score touches the top margin.
	assert.deepEqual(at(chart.querySelector('.lo-chart-dot'), ['cx', 'cy']), [980, 16]);
});

// ====================================
// ======= 2/ Errors in words =========
// ====================================

test('a worker error is said in the words of the Optimiser, of the engine, or as a failure', async () => {
	const page = openPage({ workers: true, threads: 2 });
	const statusAfter = async (code) => {
		page.$(page.$('lo-run').hidden ? 'lo-retry' : 'lo-run').click();
		await page.clock.advance(1);
		page.workers[page.workers.length - 1].onmessage({
			data: { type: 'error', code, message: 'why', values: {} }
		});
		return page.$('lo-status').textContent;
	};
	assert.equal(await statusAfter('no_dead_key'), said('layout_optimizer.error.no_dead_key'));
	assert.equal(
		await statusAfter('similarity_empty'),
		said('layout_analysis.error.similarity_empty')
	);
	assert.equal(
		await statusAfter('unheard_of'),
		said('layout_optimizer.error.failed', { message: 'why' })
	);
	// Without a catalogue a key stands for its sentence.
	page.window._i18n_strings = undefined;
	assert.equal(await statusAfter('no_dead_key'), 'layout_optimizer.error.failed');
});

test('a run that breaks says at which stage, and offers to try again', async () => {
	const page = openPage({ workers: true, threads: 2 });
	const boom = () => {
		throw new Error('boom');
	};
	/** The status of a run where `owner[name]` fails, put back afterwards. */
	const failing = async (owner, name) => {
		const real = owner[name];
		owner[name] = boom;
		const button = page.$('lo-retry').hidden ? 'lo-run' : 'lo-retry';
		page.$(button).click();
		await page.clock.advance(1);
		owner[name] = real;
		assert.equal(page.$('lo-retry').hidden, false);
		return page.$('lo-status').textContent;
	};
	const stage = (id) => said(`layout_optimizer.error.stage.${id}`, { message: 'boom' });
	const { LAYOUT_ANALYSIS_SCORE_SETTINGS: settings, LAYOUT_ANALYSIS_FILES: files } = page.window;
	assert.equal(await failing(settings, 'analysisOptions'), stage('start'));
	assert.equal(await failing(files, 'builtinTables'), stage('corpus'));
	assert.equal(await failing(page.E, 'analyse'), stage('analysis'));
	assert.equal(await failing(page.window.Worker.prototype, 'postMessage'), stage('search'));

	page.$('lo-retry').click();
	await page.clock.advance(1);
	const worker = page.workers[page.workers.length - 1];
	worker.onmessage({ data: { type: 'done', result: null } });
	assert.match(
		page.$('lo-status').textContent,
		/^layout_optimizer\.error\.stage\.result\|message=./
	);
});
