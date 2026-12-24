// tools/test/analyzer-comparer/analysers-scoring.test.cjs

/**
 * ==============================================================================
 * MODULE: Other Analysers Scoring Pace
 * DESCRIPTION:
 * When comparer/analyser_tab.js scores and draws: its idle slices, restarts
 * and the header it keeps from one draw to the next.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	PARTS_PER_LAYOUT,
	word,
	computing,
	world,
	drain,
	slice,
	layout,
	open,
	scoredView,
	run
} = require('./analysers-view.cjs');

function pacing() {
	const layouts = () => ['a', 'b', 'c', 'd'].map((id, i) => layout(id, 80 - i, i));
	// A slice stops once its time is spent, the last score included.
	for (const [cost, perSlice] of [
		[5, 4],
		[8, 2],
		[100, 1]
	]) {
		const view = open();
		view.show(true);
		drain();
		view.compare(layouts());
		world.cost = () => cost;
		assert.equal(slice(), perSlice, `${cost} ms a score`);
	}

	// The table is drawn at a layout's end, at most every half second, and at the end.
	const view = open();
	view.show(true);
	drain();
	view.compare(layouts());
	world.cost = () => 60;
	const draws = [];
	while (world.queue.length > 0) {
		const before = view.scored();
		slice();
		if (view.scored() > before) draws.push([world.clock, view.status()]);
	}
	assert.deepEqual(draws, [
		[720, computing(2, 4)],
		[1440, '']
	]);

	// Exactly half a second is enough.
	const exact = open();
	exact.show(true);
	drain();
	exact.compare(layouts());
	world.cost = (call) => (call === 0 ? 484 : call === 5 ? 16 : call === 6 ? 100 : 0);
	slice();
	slice();
	assert.equal(world.clock, 500);
	assert.equal(exact.scored(), 1);
	assert.equal(exact.status(), computing(1, 4));

	// A layout half scored draws nothing, however long it has taken.
	const half = open();
	half.show(true);
	drain();
	half.compare(layouts());
	world.cost = () => 600;
	slice();
	assert.equal(half.scored(), 0);

	// The last layout is drawn however soon it ends, with or without a listener.
	const quick = open({ onScored: undefined });
	quick.show(true);
	drain();
	quick.compare(layouts());
	drain();
	assert.equal(quick.status(), '');
	assert.equal(quick.cells('d')[0].textContent, '77.0%');
}

function restarts() {
	const layouts = [layout('a', 80, 3), layout('b', 70, 2)];
	// Compared while off screen: scored once it is shown.
	const waiting = open();
	waiting.compare(layouts);
	waiting.show(true);
	drain();
	assert.equal(waiting.cells('a')[0].textContent, '80.0%');

	const view = open();
	// Shown before any comparison: nothing to score.
	view.show(false, true);
	drain();
	assert.equal(world.calls.length, 0);
	view.compare(layouts);
	world.cost = () => 100;
	slice();
	// A new comparison drops the job under way.
	world.cost = () => 0;
	view.compare(layouts);
	const stale = world.queue.shift();
	const calls = world.calls.length;
	stale();
	assert.equal(world.calls.length, calls);
	drain();
	assert.equal(world.calls.length, 1 + 2 * PARTS_PER_LAYOUT);
	// Shown again: what is scored stays scored.
	view.show(false);
	view.show(true);
	drain();
	drain();
	assert.equal(world.calls.length, 1 + 2 * PARTS_PER_LAYOUT);
	// A new finger model scores everything again, on the new profile.
	const profile = { name: 'mine' };
	world.profiles.iso = profile;
	assert.equal(world.changes.length, 1);
	world.changes[0]();
	drain();
	assert.equal(world.calls.length, 1 + 4 * PARTS_PER_LAYOUT);
	assert.equal(world.calls.at(-1).options.profile, profile);
	world.profiles = {};
	// Scrolled away: a new comparison is drawn, and waits to be scored.
	view.show(false);
	view.compare(layouts);
	assert.equal(world.queue.length, 0);
	assert.equal(view.cells('a')[0].textContent, '…');
}

function withoutBrowserSchedulers() {
	const { IntersectionObserver, setTimeout } = globalThis;
	const idle = window.requestIdleCallback;
	// No observer: the view counts as shown. No idle callback: a timer does.
	globalThis.IntersectionObserver = undefined;
	window.requestIdleCallback = undefined;
	const delays = [];
	globalThis.setTimeout = (fn, delay) => {
		delays.push(delay);
		world.queue.push(fn);
	};
	try {
		const view = open();
		view.compare([layout('a', 80, 3)]);
		drain();
		assert.equal(view.cells('a')[0].textContent, '80.0%');
		assert.equal(delays[0], 0);
	} finally {
		Object.assign(globalThis, { IntersectionObserver, setTimeout });
		window.requestIdleCallback = idle;
	}
}

function headerIsKept() {
	const layouts = [layout('a', 80, 3), layout('b', 70, 2)];
	const view = scoredView(layouts);
	const header = view.one('thead');
	const body = view.one('tbody');
	const wrap = view.one('section.la-table-wrap');
	/** The element's left edge reads 100 px before a draw, 130 px after it. */
	const moving = (element) => {
		const lefts = [100, 130];
		element.getBoundingClientRect = () => ({ left: lefts.shift() ?? 130 });
		element.focus();
		assert.equal(document.activeElement, element);
	};
	moving(view.sortButton('kla.custom'));
	wrap.scrollLeft = 5;
	view.choose('scores');
	assert.equal(view.one('thead'), header);
	assert.notEqual(view.one('tbody'), body);
	assert.equal(view.all('tbody').length, 1);
	// The focused button keeps its place on screen.
	assert.equal(wrap.scrollLeft, 35);
	// Neither a cell that is drawn anew nor a control outside the table moves it.
	moving(view.one('tbody th'));
	view.choose('scores');
	assert.equal(wrap.scrollLeft, 35);
	moving(view.one('select'));
	view.choose('scores');
	assert.equal(wrap.scrollLeft, 35);
	// Other words draw a new header.
	view.compare(layouts, {
		tables: { fidelity: { kla: 'close', carpalx: 'close', a200: 'close' } }
	});
	assert.notEqual(view.one('thead'), header);
	assert.equal(view.one('.la-fidelity').textContent, word('fidelity.close'));
}

run('analysers scoring', [pacing, restarts, withoutBrowserSchedulers, headerIsKept]);
