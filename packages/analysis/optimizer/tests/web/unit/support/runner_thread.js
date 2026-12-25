// packages/analysis/optimizer/tests/web/unit/support/runner_thread.js

/**
 * ==============================================================================
 * MODULE: Runner Thread
 * DESCRIPTION:
 * The thread the runner's tests hold: the real engine, optimizer and runner of the
 * page, whose clock moves by what the test says each step and each analysis takes,
 * and whose slices run when the test asks for the next one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { TEXT, openPage, plain } = require('./optimizer_page.js');

const { E, O, clock, window } = openPage({ mount: false });
const RUNNER = window.LAYOUT_OPTIMIZER_RUNNER;
const TABLES = E.ngramsFromText(TEXT);
const AZERTY = E.libraryLayouts().find((layout) => layout.id === 'azerty');

const timers = [];
window.setTimeout = (callback, delay) => timers.push({ callback, delay });

// How long the test says one step of the search, or one analysis, takes (ms).
let stepTime = 0;
let analyseTime = 0;
const steps = [];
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
	steps.length = 0;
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

module.exports = {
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
};
