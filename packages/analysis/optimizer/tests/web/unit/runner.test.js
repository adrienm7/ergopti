// packages/analysis/optimizer/tests/web/unit/runner.test.js

/**
 * ==============================================================================
 * MODULE: Optimizer Runner Tests
 * DESCRIPTION:
 * Runs the real runner beside the real engine and optimizer, holding the clock
 * and the timers: the messages of a search, when its slices yield and when it
 * says where it is, stopping, the library scan, and the comparison's summary.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { createRequire } = require('node:module');

const ROOT = path.resolve(__dirname, '../../../../../..');
const repoPaths = createRequire(path.join(ROOT, 'package.json'))('#paths');
const ENGINE = path.join(repoPaths.abs('lab.ui'), 'layout_analysis');
const SOURCES = [
	path.join(ENGINE, '_generated', 'analysis_data.js'),
	path.join(ENGINE, 'analysis_engine.js'),
	path.join(__dirname, '../../../src/common/optimizer_core.js'),
	path.join(__dirname, '../../../src/web/optimizer_runner.js')
].map((file) => new vm.Script(fs.readFileSync(file, 'utf8'), { filename: file }));

const LIBRARY = ['azerty', 'bepo', 'colemak', 'ergol', 'qwerty'];
const TEXT =
	'Le chat dort sur le tapis rouge, la souris danse dans la cuisine. ' +
	'Un vieux garçon juge ce whisky blond qui fume, puis il part vers la forêt.';

// What the test holds of the runner's thread.
const clock = { now: 1_000_000 };
const timers = [];
const context = vm.createContext({
	// Stryker's instrumented sources read the active mutant here.
	process: { env: process.env },
	console,
	setTimeout: (callback, delay) => timers.push({ callback, delay }),
	Date: class extends Date {
		static now() {
			return clock.now;
		}
	}
});
SOURCES[0].runInContext(context);
const data = vm.runInContext('LAYOUT_ANALYSIS_DATA', context);
data.layouts = data.layouts.filter((layout) => LIBRARY.includes(layout.id));
for (const source of SOURCES.slice(1)) source.runInContext(context);
const E = vm.runInContext('LAYOUT_ANALYSIS', context);
const O = vm.runInContext('LAYOUT_OPTIMIZER', context);
const RUNNER = vm.runInContext('LAYOUT_OPTIMIZER_RUNNER', context);
const TABLES = E.ngramsFromText(TEXT);
const AZERTY = E.libraryLayouts().find((layout) => layout.id === 'azerty');

const plain = (value) => JSON.parse(JSON.stringify(value));
/** A weight so high that no swap is worth its change: the start stays the best. */
const NEVER_BETTER = 1e9;

// How long the test says one step of the search, or one analysis, takes (ms).
let stepTime = 0;
let analyseTime = 0;
let steps = [];
const createSearch = O.createSearch;
O.createSearch = (...args) => {
	const search = createSearch(...args);
	const step = search.step;
	search.step = (count) => {
		steps.push(count);
		clock.now += stepTime;
		return step(count);
	};
	return search;
};
const analyse = E.analyse;
E.analyse = (...args) => {
	clock.now += analyseTime;
	return analyse(...args);
};

function reset(times = {}) {
	timers.length = 0;
	steps = [];
	stepTime = times.step || 0;
	analyseTime = times.analyse || 0;
}

/** Runs the next queued slice. */
const slice = () => timers.shift().callback();
const drain = () => {
	for (let i = 0; timers.length; i++) {
		assert.ok(i < 2000, 'the runner never stops queuing slices');
		slice();
	}
};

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

test('stop asked while a slice reports ends the run before it returns', () => {
	reset({ step: 40 });
	const seen = [];
	let afterStop = null;
	const run = RUNNER.start(request({ iterations: 1000 }), (message) => {
		seen.push(message.type);
		if (seen.length > 1) return;
		run.stop();
		afterStop = seen.slice();
	});
	slice();

	assert.deepEqual(afterStop, ['progress', 'progress', 'done']);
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

// ============================
// ======= 4/ The library =====
// ============================

/** Starts a scan; `seen` holds what it posted. */
function scan(values, times) {
	reset(times);
	const seen = [];
	const asked = Object.assign(
		{ layout: AZERTY, tables: TABLES, analysis: { keyboard: 'ergodox' } },
		values
	);
	const run = RUNNER.scoreLibrary(asked, (message) => seen.push(plain(message)));
	return { run, seen, asked };
}

test("each library layout gets the engine's score and likeness on the run's keyboard", () => {
	const { seen, asked } = scan();
	assert.deepEqual(seen, []);
	drain();

	const table = E.prepareNgrams(TABLES);
	const likeness = (layout, options) =>
		plain(E.layoutSimilarity(asked.layout, layout, table, options));
	const expected = Array.from(E.libraryLayouts()).map((layout) => {
		const result = analyse(layout, table, asked.analysis);
		const similarity = likeness(layout, { keyboard: 'ergodox' });
		return plain({
			id: layout.id,
			name: layout.name,
			score: result.score.total,
			mark: result.score.mark,
			reference: result.score.reference,
			incomplete: result.incomplete,
			similarity: { weighted: similarity.weighted, unweighted: similarity.unweighted }
		});
	});
	// The premise: the keyboard changes what is alike.
	assert.ok(
		E.libraryLayouts().some(
			(layout) =>
				likeness(layout, { keyboard: 'ergodox' }).weighted.sameFingerRow !==
				likeness(layout, {}).weighted.sameFingerRow
		)
	);
	assert.deepEqual(seen.at(-1), { type: 'library_done', entries: expected });
});

test('the scan yields every 40 ms and says how far it is', () => {
	const { seen } = scan({}, { analyse: 10 });
	slice();

	assert.deepEqual(seen, [{ type: 'library_progress', done: 4, total: 5 }]);
	assert.deepEqual(
		timers.map((timer) => timer.delay),
		[0]
	);
	slice();
	assert.deepEqual(seen.slice(1, -1), [{ type: 'library_progress', done: 5, total: 5 }]);
	assert.equal(seen.at(-1).type, 'library_done');
	assert.equal(timers.length, 0);
});

test('a stopped scan says nothing more', () => {
	const { run, seen } = scan({}, { analyse: 40 });
	slice();
	run.stop();
	drain();

	assert.deepEqual(seen, [{ type: 'library_progress', done: 1, total: 5 }]);
});

test('a scan of an unreadable corpus fails at once', () => {
	const { run, seen } = scan({ tables: null });

	assert.equal(seen.length, 1);
	assert.deepEqual([seen[0].type, seen[0].code, seen[0].values], ['error', '', {}]);
	assert.equal(timers.length, 0);
	run.stop();
});

test('a scan that fails on a layout says why and ends', () => {
	const { seen } = scan({ analysis: { keyboard: 'nowhere' } });
	drain();

	assert.deepEqual(seen, [
		{
			type: 'error',
			code: '',
			values: {},
			message: 'layout_analysis: unknown keyboard nowhere'
		}
	]);
});

// ============================
// ======= 5/ The summary =====
// ============================

/** A scan's entry, on QWERTY's total of -100: its mark is 200 + its score. */
const entry = (id, score, sameKey, sameFingerRow, incomplete = false) => ({
	id,
	name: id.toUpperCase(),
	score,
	mark: 200 + score,
	reference: -100,
	incomplete,
	similarity: {
		weighted: { sameKey, sameFingerRow },
		unweighted: { sameKey: 1, sameFingerRow: 2 }
	}
});
const summary = (entries, optimized, settings) =>
	plain(RUNNER.librarySummary(entries, optimized, { smallGap: 2, closest: 9, ...settings }));

test('the summary lists the most alike layouts and the best complete one, with their gaps', () => {
	const low = entry('low', -90, 10, 50);
	const high = entry('high', -80, 30, 20);
	const half = entry('half', -10, 30, 20, true);
	const finger = entry('finger', -85, 30, 40);
	const equal = entry('equal', -70, 30, 20);
	const entries = [low, high, half, finger, equal];
	const given = plain(entries);

	const found = summary(entries, -50, { closest: 4 });

	// The optimized mark is 150, the best complete layout's is 130 (equal's).
	const row = (from, gap) => ({ ...from, gap, percent: (100 * gap) / 130 });
	assert.deepEqual(found, {
		closest: [row(finger, 35), row(half, -40), row(equal, 20), row(high, 30)],
		best: row(equal, 20),
		verdict: 'optimized_ahead',
		smallGap: 2,
		mark: 150
	});
	assert.deepEqual(entries, given);
});

test('every complete layout ranks before an incomplete one, whatever the order', () => {
	const half = entry('half', -10, 0, 0, true);
	const full = entry('full', -90, 0, 0);

	assert.equal(summary([half, full], -50).best.id, 'full');
	assert.equal(summary([full, half], -50).best.id, 'full');
	const low = entry('low', -95, 0, 0);
	assert.equal(summary([full, low], -50).best.id, 'full');
	assert.equal(summary([low, full], -50).best.id, 'full');
	const other = entry('other', -20, 0, 0, true);
	assert.equal(summary([other, half], -50).best.id, 'half');
});

test("the verdict reads the best layout's gap against the small gap", () => {
	const verdict = (optimized, smallGap) =>
		summary([entry('qwerty', -100, 0, 0)], optimized, { smallGap }).verdict;

	// QWERTY's mark is 100, so a score of -50 (mark 150) is a gap of 50 %.
	assert.equal(verdict(-50, 50), 'small_gap');
	assert.equal(verdict(-50, 49.9), 'optimized_ahead');
	assert.equal(verdict(-100, 0), 'small_gap');
	assert.equal(verdict(-101, 0), 'existing_better');
});

test('a summary of no or unreadable results is refused', () => {
	const fine = entry('fine', -90, 0, 0);
	const refuse = (message, entries, optimized = -50, settings = {}) =>
		assert.throws(() => summary(entries, optimized, settings), { message });

	const none = 'layout_optimizer: no library layout to compare with';
	refuse(none, []);
	refuse(none, 'entries');
	refuse(none, undefined);
	refuse('layout_optimizer: the optimized score NaN is not a number', [fine], NaN);
	const totals = 'layout_optimizer: the library layouts are not on one QWERTY total';
	refuse(totals, [{ ...fine, reference: Infinity }]);
	refuse(totals, [fine, { ...fine, id: 'other', reference: -99 }]);
	refuse('layout_optimizer: small gap -1 is not a number ≥ 0', [fine], -50, { smallGap: -1 });
	refuse('layout_optimizer: small gap NaN is not a number ≥ 0', [fine], -50, { smallGap: NaN });
	refuse('layout_optimizer: 0 alike layouts to list', [fine], -50, { closest: 0 });
	refuse('layout_optimizer: 1.5 alike layouts to list', [fine], -50, { closest: 1.5 });
	const bad = 'layout_optimizer: bad has no score';
	refuse(bad, [fine, { ...fine, id: 'bad', score: NaN }]);
	refuse(bad, [fine, { ...fine, id: 'bad', mark: Infinity }]);
	assert.equal(summary([fine], -50, { closest: 1 }).closest.length, 1);
});
