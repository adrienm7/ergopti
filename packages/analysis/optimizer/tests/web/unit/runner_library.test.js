// packages/analysis/optimizer/tests/web/unit/runner_library.test.js

/**
 * ==============================================================================
 * MODULE: Optimizer Runner Library Tests
 * DESCRIPTION:
 * The scan that scores the library after a run, in slices the test runs one by
 * one, and the summary that says which existing layout comes close.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const {
	AZERTY,
	E,
	RUNNER,
	TABLES,
	analyse,
	drain,
	plain,
	reset,
	slice,
	timers
} = require('../support/runner_thread.js');

// ============================
// ======= 1/ The library =====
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
// ======= 2/ The summary =====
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
