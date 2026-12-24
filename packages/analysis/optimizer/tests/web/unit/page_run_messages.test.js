// packages/analysis/optimizer/tests/web/unit/page_run_messages.test.js

/**
 * ==============================================================================
 * MODULE: Optimiser Page, Messages of a Run
 * DESCRIPTION:
 * What the page shows for each message its workers post during a search:
 * progress, better layouts, results, errors and Stop, and how a search ends:
 * its line, its button, the focus, the workers ended, the scroll to the
 * answer. The test answers for the workers, with exact messages.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { change, openPage, plain, said, settle } = require('../support/optimizer_page.js');

const LAUNCH = ['lo-run', 'lo-stop', 'lo-retry'];
const LOADING = said('layout_optimizer.status.loading');
const DONE = { shown: ['lo-run'], enabled: ['lo-run'], focus: 'lo-run' };
const RUNNING = { shown: ['lo-stop'], enabled: ['lo-stop'], focus: 'lo-stop' };
const FAILED = { shown: ['lo-retry'], enabled: ['lo-run'], focus: 'lo-retry' };
const NOTHING_MOVED = { share: 0, count: 0, units: [] };

/** The search's button: the one shown, whether Run and Stop answer, and the focus. */
const launch = (page) => ({
	shown: LAUNCH.filter((id) => !page.$(id).hidden),
	enabled: ['lo-run', 'lo-stop'].filter((id) => !page.$(id).disabled),
	focus: page.document.activeElement.id
});

/** The line under the button: its words and whether they are an error's. */
const status = (page) => ({
	text: page.$('lo-status').textContent,
	error: page.$('lo-status').classList.contains('lo-error')
});
const running = (evaluations, seconds) => ({
	text: said('layout_optimizer.status.running', { evaluations, seconds }),
	error: false
});
const done = (evaluations, seconds) => ({
	text: said('layout_optimizer.status.done', { evaluations, seconds }),
	error: false
});

/**
 * A page whose search has just posted its requests, the focus on its button.
 * `cost` is what QWERTY costs there, so a total of -cost × k marks 100 × (2 - k).
 */
async function searching({ values = {}, ...options } = {}) {
	const page = openPage({ library: ['azerty', 'qwerty'], workers: true, ...options });
	for (const [id, value] of Object.entries(values)) change(page.$(id), value);
	page.$('lo-run').focus();
	page.$('lo-run').click();
	await settle();
	const { start, tables, analysis } = page.workers[0].sent[0].request;
	page.cost = -page.E.analyse(start, tables, analysis).score.reference;
	page.start = start;
	page.say = (worker, message) => page.workers[worker].onmessage({ data: message });
	return page;
}

/** A layout with two of the start's keys swapped. */
function swapped(page, a, b) {
	const rows = { ...page.start.rows, [a]: page.start.rows[b], [b]: page.start.rows[a] };
	return { ...page.start, id: 'azerty_optimized', name: 'found', rows };
}

/** A progress message; `best` and `bestEngine` are shares of QWERTY's cost. */
function progress(page, { best = 1, bestEngine = best, layout = null, change: moved, ...at }) {
	return {
		type: 'progress',
		progress: {
			restart: 0,
			iteration: 0,
			evaluations: 0,
			startScore: -page.cost,
			best: -page.cost * best,
			bestEngine: -page.cost * bestEngine,
			...at
		},
		layout,
		change: layout ? moved || NOTHING_MOVED : null
	};
}

/** A worker's result; `score` and `engineScore` are shares of QWERTY's cost. */
function result(page, { score = 1, engineScore = score, ...over }) {
	return {
		type: 'done',
		result: {
			method: 'late_acceptance',
			score: -page.cost * score,
			engineScore: -page.cost * engineScore,
			restart: 0,
			evaluations: 0,
			layout: swapped(page, 'KeyQ', 'KeyW'),
			change: NOTHING_MOVED,
			...over
		}
	};
}

const ended = (page) => page.workers.map((worker) => worker.ended);
const sentTypes = (page) => page.workers.map(({ sent }) => sent.map((message) => message.type));

// ================================
// ======= 1/ Progress ============
// ================================

test('the bar is the mean of what each worker has done of its restarts', async () => {
	const page = await searching({ values: { 'lo-restarts': '5' } });
	const bar = () => page.$('lo-progress').value;
	assert.equal(bar(), 0);
	// Restarts 0 to 2: one and a half of three done, the other worker silent.
	page.say(0, progress(page, { restart: 1, iteration: 2000, evaluations: 1500 }));
	assert.equal(bar(), 0.25);
	assert.deepEqual(status(page), running('1,500', '0'));
	// Restarts 3 and 4: one and a quarter of two done, 0.625.
	page.say(1, progress(page, { restart: 4, iteration: 1000, evaluations: 700 }));
	assert.equal(bar(), 0.5625);
	assert.deepEqual(status(page), running('2,200', '0'));
	// All of three restarts and some: no more than one whole share.
	page.say(0, progress(page, { restart: 2, iteration: 8000, evaluations: 1600 }));
	assert.equal(bar(), 0.8125);
	assert.deepEqual(launch(page), RUNNING);
});

test('the bar follows the time when it is ahead of the restarts', async () => {
	const page = await searching({ values: { 'lo-seconds': '20', 'lo-restarts': '1' } });
	await page.clock.advance(5000);
	page.say(0, progress(page, { iteration: 400, evaluations: 12 }));
	assert.equal(page.$('lo-progress').value, 0.25, 'five seconds of twenty, over 400 of 4000');
	assert.deepEqual(status(page), running('12', '5'));
	await page.clock.advance(35000);
	page.say(0, progress(page, { iteration: 400, evaluations: 13 }));
	assert.equal(page.$('lo-progress').value, 1);
	assert.deepEqual(status(page), running('13', '40'));
});

test('seconds emptied during a search count as the default thirty', async () => {
	const page = await searching({ values: { 'lo-restarts': '1' } });
	change(page.$('lo-seconds'), '');
	await page.clock.advance(3000);
	page.say(0, progress(page, {}));
	assert.equal(page.$('lo-progress').value, 0.1);
});

test('a layout is shown only when it beats the best one shown', async () => {
	const page = await searching();
	const best = () => page.$('lo-score-best').textContent;
	const moved = () => page.$('lo-changed').textContent;
	const changed = (count) => said('layout_optimizer.result.changed', { count });
	const two = swapped(page, 'KeyQ', 'KeyW');
	// The tile shows the engine's score, the search ranks by its objective.
	page.say(0, progress(page, { best: 0.8, bestEngine: 0.75, layout: two }));
	assert.deepEqual([best(), moved()], ['125.00', changed(2)]);
	page.say(1, progress(page, { best: 0.9, bestEngine: 0.5, layout: page.start }));
	assert.deepEqual([best(), moved()], ['125.00', changed(2)], 'a worse one');
	page.say(1, progress(page, { best: 0.8, bestEngine: 0.6, layout: page.start }));
	assert.deepEqual([best(), moved()], ['125.00', changed(2)], 'an equal one');
	page.say(1, progress(page, { best: 0.5, bestEngine: 0.4 }));
	assert.deepEqual([best(), moved()], ['125.00', changed(2)], 'a better one without its layout');
	page.say(1, progress(page, { best: 0.5, bestEngine: 0.5, layout: page.start }));
	assert.deepEqual([best(), moved()], ['150.00', changed(0)], 'a better one');
	assert.deepEqual(status(page), running('0', '0'));
	assert.deepEqual(page.logs.error, []);
});

test('a better layout says what it moves and keeps the result’s buttons waiting', async () => {
	const page = await searching();
	const change2 = { share: 12.5, count: 2, units: [{ cells: ['a', 'A'], share: 12.5 }] };
	const layout = swapped(page, 'KeyQ', 'KeyW');
	page.say(0, progress(page, { best: 0.5, layout, change: change2 }));
	const percent = said('layout_optimizer.library.percent', { value: '12.5' });
	assert.equal(page.$('lo-tradeoff-list').textContent, `a A ${percent} `);
	assert.equal(page.$('lo-tradeoff-meter').value, 12.5);
	assert.equal(page.$('lo-open-editor').disabled, true);
	assert.equal(page.$('lo-get-download').disabled, true);
	assert.equal(page.$('lo-shelf-list').children.length, 1);
});

test('the chart gains a point only when the best rises, and at the end', async () => {
	const page = await searching({ values: { 'lo-restarts': '1' } });
	const points = () => page.$('lo-chart-rows').children.length;
	page.say(0, progress(page, { best: 0.9 }));
	assert.equal(points(), 1);
	page.say(0, progress(page, { best: 0.9 }));
	assert.equal(points(), 1);
	page.say(0, result(page, { score: 0.9 }));
	assert.equal(points(), 2);
});

// ================================
// ======= 2/ Results =============
// ================================

test('the search ends once every worker has answered, on the best result', async () => {
	const page = await searching();
	await page.clock.advance(12340);
	page.say(0, progress(page, { evaluations: 900, best: 0.7 }));
	page.say(1, progress(page, { evaluations: 300, best: 0.9 }));
	page.say(0, result(page, { score: 0.6, engineScore: 0.75, evaluations: 1000, method: 'tabu' }));
	assert.deepEqual(launch(page), RUNNING);
	assert.deepEqual(ended(page), [0, 0]);
	assert.equal(page.$('lo-result-method').textContent, '');
	// The first worker's count is its result's, the second's its progress's.
	page.say(1, progress(page, { evaluations: 400, best: 0.9 }));
	assert.deepEqual(status(page), running('1,400', '12'));

	page.say(1, result(page, { score: 0.9, evaluations: 500, layout: page.start }));
	assert.deepEqual(status(page), done('1,500', '12.3'));
	assert.deepEqual(launch(page), DONE);
	assert.equal(page.$('lo-progress').value, 1);
	assert.equal(page.$('lo-score-best').textContent, '125.00');
	assert.equal(
		page.$('lo-changed').textContent,
		said('layout_optimizer.result.changed', { count: 2 })
	);
	const plainName = said('layout_optimizer.method.tabu.plain');
	const technical = said('layout_optimizer.method.tabu.label');
	assert.equal(
		page.$('lo-result-method').textContent,
		said('layout_optimizer.result.method', { name: `${plainName} (${technical})` })
	);
	assert.equal(page.$('lo-open-editor').disabled, false);
	assert.equal(page.$('lo-open-comparer').disabled, false);
	assert.deepEqual(page.logs.error, []);
});

test('a finished search ends its workers and has the library scored in a new one', async () => {
	const page = await searching({ values: { 'lo-restarts': '1' } });
	const { tables, analysis } = page.workers[0].sent[0].request;
	const layout = swapped(page, 'KeyQ', 'KeyW');
	page.say(0, result(page, { score: 0.8, layout }));
	assert.deepEqual(ended(page), [1, 0]);
	assert.deepEqual(page.workers[1].sent, [
		{ type: 'library', request: { layout: plain(layout), tables, analysis } }
	]);
	assert.equal(page.$('lo-library-status').textContent, said('layout_optimizer.library.starting'));
});

test('a second search clears the first one’s result and ends its library scan', async () => {
	const page = await searching({ values: { 'lo-restarts': '1' } });
	page.say(0, result(page, { score: 0.8 }));
	page.$('lo-run').click();
	await settle();
	assert.deepEqual(ended(page), [1, 1, 0]);
	assert.equal(page.$('lo-result-method').textContent, '');
	assert.equal(page.$('lo-open-editor').disabled, true);
	assert.equal(page.$('lo-open-comparer').disabled, true);
	assert.equal(page.$('lo-library').hidden, true);
	assert.equal(page.$('lo-score-best').textContent, page.$('lo-score-start').textContent);
});

test('a message of a search that has ended changes nothing', async () => {
	const page = await searching({ values: { 'lo-restarts': '1' } });
	page.say(0, result(page, { score: 0.8, evaluations: 10 }));
	page.say(0, progress(page, { best: 0.1, evaluations: 99, layout: page.start }));
	page.say(0, { type: 'error', code: 'worker', message: 'late' });
	page.say(0, result(page, { score: 0.1, evaluations: 99 }));
	assert.deepEqual(status(page), done('10', '0.0'));
	assert.deepEqual(launch(page), DONE);
	assert.equal(page.$('lo-score-best').textContent, '120.00');
	assert.deepEqual([page.workers.length, page.logs.error], [2, []]);
});

// ================================
// ======= 3/ The scroll ==========
// ================================

/** The scrolls of a search from its start to its end, their node by its class. */
async function scrolls(options, before = () => {}) {
	const page = await searching({ ...options, values: { 'lo-restarts': '1' } });
	const from = page.document.scrollCalls.length;
	before(page);
	page.say(0, result(page, {}));
	return page.document.scrollCalls
		.slice(from)
		.map(({ node, options: how }) => [node.classList.contains('answer'), plain(how)]);
}

test('a search that ends brings its answer into view, smoothly', async () => {
	assert.deepEqual(await scrolls({}), [[true, { behavior: 'smooth', block: 'start' }]]);
});

test('under reduced motion, the answer comes into view at once', async () => {
	assert.deepEqual(await scrolls({ reducedMotion: true }), [
		[true, { behavior: 'auto', block: 'start' }]
	]);
});

test('a reader on another view is not moved', async () => {
	const toPrepare = (page) => page.root.querySelector('button[data-view="prepare"]').click();
	assert.deepEqual(await scrolls({}, toPrepare), []);
});

test('Stop asks every worker to stop and their results end the search, unmoved', async () => {
	const page = await searching();
	page.$('lo-stop').click();
	assert.deepEqual(sentTypes(page), [
		['start', 'stop'],
		['start', 'stop']
	]);
	assert.deepEqual(ended(page), [0, 0]);
	assert.deepEqual(status(page), { text: LOADING, error: false });
	page.say(0, result(page, { score: 0.8, evaluations: 20 }));
	page.say(1, result(page, { score: 0.9, evaluations: 22 }));
	assert.deepEqual(status(page), {
		text: said('layout_optimizer.status.stopped', { evaluations: 42, seconds: '0.0' }),
		error: false
	});
	assert.deepEqual(launch(page), DONE);
	assert.deepEqual(page.document.scrollCalls, []);
});

// ================================
// ======= 4/ Failures ============
// ================================

test('a worker’s refusal ends the search in its words, with Try again', async () => {
	const page = await searching();
	page.say(1, {
		type: 'error',
		code: 'option_value',
		values: { option: 'method' },
		message: 'method is unknown'
	});
	assert.deepEqual(status(page), {
		text: said('layout_optimizer.error.option_value', { option: 'method' }),
		error: true
	});
	assert.deepEqual(launch(page), FAILED);
	assert.equal(page.$('lo-progress').value, 1);
	assert.deepEqual(sentTypes(page), [
		['start', 'stop'],
		['start', 'stop']
	]);
	assert.deepEqual(ended(page), [1, 1]);
	assert.deepEqual(page.document.scrollCalls, []);
	assert.deepEqual(page.logs.error, [
		['[layout_optimizer] a runner failed:', 'option_value', 'method is unknown']
	]);
});

test('a worker that breaks is said without the browser’s own report', async () => {
	for (const [event, logged] of [
		[{ message: 'out of memory' }, 'out of memory'],
		[{}, '']
	]) {
		const page = await searching();
		let prevented = 0;
		page.workers[0].onerror({ ...event, preventDefault: () => (prevented += 1) });
		assert.equal(prevented, 1);
		assert.deepEqual(status(page), { text: said('layout_optimizer.error.worker'), error: true });
		assert.deepEqual(launch(page), FAILED);
		assert.deepEqual(page.logs.error, [['[layout_optimizer] a runner failed:', 'worker', logged]]);
	}
});

test('a result the page cannot show ends the search with Try again', async () => {
	const page = await searching();
	page.say(0, { type: 'progress', progress: null, layout: page.start });
	const [[words, error]] = page.logs.error;
	assert.equal(words, '[layout_optimizer] the run failed at its result stage:');
	assert.deepEqual(status(page), {
		text: said('layout_optimizer.error.stage.result', { message: error.message }),
		error: true
	});
	assert.deepEqual(launch(page), FAILED);
	assert.deepEqual(ended(page), [1, 1]);
});

test('a runner that cannot be ended does not keep the others running', async () => {
	const page = await searching();
	page.workers[0].terminate = () => {
		throw new Error('already gone');
	};
	page.say(1, { type: 'progress', progress: null, layout: page.start });
	assert.deepEqual(ended(page), [0, 1]);
	assert.deepEqual(launch(page), FAILED);
	const [words, error] = page.logs.error[1];
	assert.equal(words, '[layout_optimizer] a runner could not be ended:');
	assert.equal(error.message, 'already gone');
});

test('a failure after the end is logged and leaves the result as it is', async () => {
	const page = await searching({ values: { 'lo-restarts': '1' } });
	page.root.querySelector('.answer').scrollIntoView = () => {
		throw new Error('no scroll');
	};
	page.say(0, result(page, { score: 0.8, evaluations: 10 }));
	assert.deepEqual(status(page), done('10', '0.0'));
	assert.deepEqual(launch(page), DONE);
	assert.equal(page.logs.error.length, 1);
	const [words, error] = page.logs.error[0];
	assert.equal(words, '[layout_optimizer] a message after the run ended failed:');
	assert.equal(error.message, 'no scroll');
});
