// packages/analysis/optimizer/tests/web/unit/runner.test.js

/**
 * ==============================================================================
 * MODULE: Optimizer Runner Tests
 * DESCRIPTION:
 * Runs the real runner beside the real engine and optimizer, holding the clock
 * and the timers: the messages of a search, when its slices yield and when it
 * says where it is, stopping and
 * failing.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
	AZERTY,
	E,
	O,
	RUNNER,
	TABLES,
	analyse,
	createSearch,
	drain,
	plain,
	reset,
	slice,
	steps,
	timers
} = require('../support/runner_thread.js');

/** A weight so high that no swap is worth its change: the start stays the best. */
const NEVER_BETTER = 1e9;

const request = (values) =>
	Object.assign(
		{
			start: AZERTY,
			options: {},
			tables: TABLES,
			analysis: { keyboard: 'iso' },
			share: 1,
			seed: 3,
			restarts: 1,
			firstRestart: 0,
			iterations: 40,
			method: 'annealing',
			startMode: 'layout',
			identity: { id: 'found', name: 'Found' },
			changeWeight: 0
		},
		values
	);

/** Starts a run; `seen` holds what it posted. */
function start(values, times) {
	reset(times);
	const seen = [];
	const asked = request(values);
	const run = RUNNER.start(asked, (message) => seen.push(plain(message)));
	return { run, seen, asked };
}

/** The same search on the optimizer's own API, without the runner. */
function ownSearch(asked) {
	const problem = O.problem(E, asked.start, asked.options);
	return createSearch(problem, {
		objective: O.incrementalObjective(
			E,
			O.searchTables(E, asked.tables, asked.share),
			asked.analysis
		),
		seed: asked.seed,
		restarts: asked.restarts,
		firstRestart: asked.firstRestart,
		iterations: asked.iterations,
		method: asked.method,
		start: asked.startMode,
		changeWeight: asked.changeWeight,
		changeCost: O.changeCost(E, problem, asked.tables)
	});
}

const engineScore = (layout, asked) => analyse(layout, asked.tables, asked.analysis).score.total;

// ============================
// ======= 1/ The search ======
// ============================

test('a run ends with the search the request describes, scored on the whole corpus', () => {
	const { seen, asked } = start({
		seed: 7,
		restarts: 2,
		firstRestart: 3,
		iterations: 30,
		method: 'late_acceptance',
		startMode: 'random',
		share: 0.5
	});
	assert.deepEqual(seen, []);
	drain();

	const own = ownSearch(asked);
	own.step(Infinity);
	const expected = plain(own.result(asked.identity));
	const { result } = seen.at(-1);
	assert.equal(seen.at(-1).type, 'done');
	assert.deepEqual(
		seen.filter((message) => message.type !== 'progress'),
		[seen.at(-1)]
	);
	assert.deepEqual(
		result,
		Object.assign({}, expected, {
			searchScore: expected.score,
			score: engineScore(result.layout, asked),
			engineScore: engineScore(result.layout, asked)
		})
	);
	assert.deepEqual([result.layout.id, result.layout.name], ['found', 'Found']);
	// The corpus was cut for the search: its score is not the whole corpus's.
	assert.notEqual(result.searchScore, result.engineScore);
});

test('the change weight is taken off the final score, for what the result changes', () => {
	const { seen, asked } = start({ changeWeight: 0.01, iterations: 30 });
	drain();

	const { result } = seen.at(-1);
	assert.ok(result.change.share > 0);
	assert.equal(result.engineScore, engineScore(result.layout, asked));
	assert.equal(result.score, result.engineScore - 0.01 * result.change.share);
});

test('a request with no change weight scores the result as the engine does', () => {
	const { seen } = start({ changeWeight: undefined });
	drain();

	const { result } = seen.at(-1);
	assert.equal(result.score, result.engineScore);
});

test('a slice runs steps of four swaps until 40 ms have passed, then yields', () => {
	const { seen } = start({ iterations: 1000 }, { step: 10 });
	slice();

	assert.deepEqual(steps, [4, 4, 4, 4]);
	assert.equal(seen[0].progress.iteration, 16);
	assert.deepEqual(
		timers.map((timer) => timer.delay),
		[0]
	);
});

test('the first slice says where the search is, with its best layout', () => {
	const { seen } = start({ changeWeight: NEVER_BETTER }, { step: 40 });
	slice();

	assert.equal(seen.length, 1);
	const [{ type, progress, layout, change }] = seen;
	assert.equal(type, 'progress');
	assert.equal(progress.iteration, 4);
	assert.deepEqual(layout.rows, plain(AZERTY.rows));
	assert.equal(layout.id, 'found');
	assert.equal(change.share, 0);
});

test('with nothing new, progress is posted every 250 ms and carries no layout', () => {
	const { seen } = start({ changeWeight: NEVER_BETTER, iterations: 1000 }, { step: 50 });
	for (let i = 0; i < 11; i++) slice();

	assert.deepEqual(
		seen.map((message) => [
			message.progress.iteration,
			message.layout && message.layout.id,
			message.change && message.change.share
		]),
		[
			[4, 'found', 0],
			[24, null, null],
			[44, null, null]
		]
	);
});

test('a new best is posted at once, with its layout', () => {
	const { seen, asked } = start({ iterations: 40 }, { step: 40 });
	drain();

	const own = ownSearch(asked);
	const better = [];
	let best = -Infinity;
	while (!own.done()) {
		const state = own.step(4);
		if (state.best > best) better.push([state.iteration, state.best]);
		best = state.best;
	}
	assert.ok(better.length > 2, 'the premise: this search improves several times');
	assert.deepEqual(
		seen
			.filter((message) => message.type === 'progress' && message.layout)
			.map((message) => [message.progress.iteration, message.progress.best]),
		better
	);
});

test('the time budget ends the search', () => {
	const { seen } = start({ iterations: 1e6, timeBudgetMs: 400 }, { step: 100 });
	drain();

	assert.equal(seen.at(-1).type, 'done');
	assert.ok(steps.length < 10, `${steps.length} steps in 400 ms of 100 ms steps`);
});

// ============================
// ======= 2/ Stopping ========
// ============================

test('stop waits for the queued slice, which ends the run with the best found', () => {
	const { run, seen, asked } = start({ iterations: 1000 }, { step: 40 });
	slice();
	seen.length = 0;

	run.stop();
	assert.deepEqual(seen, []);
	drain();

	assert.deepEqual(
		seen.map((message) => message.type),
		['progress', 'done']
	);
	assert.equal(seen[1].result.engineScore, engineScore(seen[1].result.layout, asked));
});

test('stop asked while a slice reports lets that slice end the run', () => {
	reset({ step: 40 });
	const seen = [];
	const run = RUNNER.start(request({ iterations: 1000 }), (message) => {
		seen.push(message.type);
		run.stop();
	});
	slice();

	assert.deepEqual(seen, ['progress', 'done']);
	assert.equal(timers.length, 0);
});

// ============================
// ======= 3/ Failures ========
// ============================

test("a refused request is answered with the optimizer's code and values", () => {
	const { run, seen } = start({ iterations: -1 });

	assert.deepEqual(seen, [
		{
			type: 'error',
			code: 'option_value',
			values: { option: 'iterations' },
			message: 'layout_optimizer: iterations ≥ 0'
		}
	]);
	assert.equal(timers.length, 0);
	run.stop();
	assert.equal(seen.length, 1);
});

test('a failure with no code says its message', () => {
	const { seen } = start({ tables: null });

	assert.equal(seen.length, 1);
	assert.deepEqual(
		[seen[0].type, seen[0].code, seen[0].values, typeof seen[0].message],
		['error', '', {}, 'string']
	);
	assert.notEqual(seen[0].message, '');
});

/** A run whose first progress the receiver refuses by throwing `error`. */
function refused(error) {
	reset({ step: 40 });
	const seen = [];
	RUNNER.start(request({ iterations: 1000 }), (message) => {
		if (message.type === 'progress') throw error;
		seen.push(plain(message));
	});
	slice();
	return seen;
}

test('a slice that fails ends the run with an error', () => {
	assert.deepEqual(refused(new Error('refused')), [
		{ type: 'error', code: '', values: {}, message: 'refused' }
	]);
	assert.equal(timers.length, 0);
	assert.deepEqual(
		refused(Object.assign(new Error('worded'), { code: 'some_code', values: { n: 1 } })),
		[{ type: 'error', code: 'some_code', values: { n: 1 }, message: 'worded' }]
	);
});
