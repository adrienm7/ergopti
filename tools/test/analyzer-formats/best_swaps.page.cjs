// tools/test/analyzer-formats/best_swaps.page.cjs

/**
 * ==============================================================================
 * MODULE: Best Swaps Panel Page
 * DESCRIPTION:
 * A mounted « Best swaps » block for its tests: the document, the timers, the
 * clock and the fake optimiser and engine.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');
const { createDocument } = require('./dom.cjs');

/** createElement refuses a tag that is no name, as a browser's does. */
function strict(document) {
	const create = document.createElement;
	document.createElement = (tag) => {
		assert.match(tag, /^[a-z][a-z0-9]*$/, 'InvalidCharacterError');
		return create(tag);
	};
	return document;
}

/** A document whose <progress> and <data> reflect value and max, as a browser's do. */
function page() {
	const document = strict(createDocument());
	const create = document.createElement;
	document.createElement = (tag) => {
		const node = create(tag);
		if (tag === 'progress' || tag === 'data')
			for (const name of ['value', 'max'])
				Object.defineProperty(node, name, {
					get: () => node.getAttribute(name),
					set: (value) => node.setAttribute(name, value)
				});
		return node;
	};
	return document;
}

const say = (key, values) => (values ? `${key} ${JSON.stringify(values)}` : key);
const word = (name, values) => say(`layout_analysis.${name}`, values);
const codeOf = (u) => `Key${u}`;

/** The fake optimiser over one key per unit; a `refusal` set on it is thrown. */
function fakeOptimizer({ units, gainOf, cost, clock, log }) {
	const rows = () =>
		Object.fromEntries(units.map((unit, u) => [codeOf(u), [...unit.cells, null, null]]));
	const before = rows();
	const optimizer = {
		problem(engine, layout) {
			if (optimizer.refusal !== undefined) throw optimizer.refusal;
			log.problems.push({ engine, layout });
			const start = units.map((_, u) => u);
			return {
				units,
				slots: start.map((u) => ({ kind: 'key', code: codeOf(u) })),
				start,
				movable: start
			};
		},
		layoutOf: () => ({ rows: rows() }),
		incrementalObjective() {
			const objective = (layout) => {
				clock.now += cost;
				const moves = Object.keys(before)
					.filter((code) => layout.rows[code][0] !== before[code][0])
					.map((code) => `${layout.rows[code][0]}>${before[code][0]}`)
					.sort();
				return moves.length ? gainOf(moves.join(',')) : 0;
			};
			objective.accept = () => {};
			return objective;
		},
		allowed: () => true
	};
	return optimizer;
}

/** The fake engine, which records what it is asked to analyse. */
function fakeEngine(log) {
	const engine = {
		analyse(layout, tables, analysis) {
			log.analyses.push({ layout, tables, analysis });
			return { score: { reference: 2 } };
		},
		// A mark linear in the score, offset so that a gain is mark(g) - mark(0).
		markIndex: (total, reference) => 40 + total * reference
	};
	return engine;
}

/** The parts of the mounted block a reader sees. */
function viewOf(box) {
	const $ = (selector) => box.querySelector(selector);
	return {
		run: $('.la-swaps-run'),
		stop: $('.la-swaps-stop'),
		bar: $('progress'),
		status: $('.la-swaps-status'),
		list: box.querySelectorAll('ol')[0],
		cycles: box.querySelectorAll('ol')[1],
		titles: box.querySelectorAll('h4')
	};
}

/** Runs the pending timers, one or all. */
function runner(timers) {
	/** Runs the next timer. */
	const tick = async () => {
		assert.ok(timers.length > 0, 'a timer is pending');
		await timers.shift()();
	};
	const flush = async () => {
		for (let n = 0; timers.length > 0; n++) {
			assert.ok(n < 500, 'the search ends');
			await tick();
		}
	};
	return { tick, flush };
}

/**
 * A mounted block over one key per character. gainOf receives a move as
 * « a>b,b>a » (a now on b's key); each scoring costs `cost` ms of the clock.
 */
function setup({
	chars = ['a', 'b', 'c', 'd'],
	gainOf = () => -1,
	cost = 0,
	context,
	prefix,
	onFound = true
} = {}) {
	const document = page();
	const timers = [];
	const clock = { now: 1000, reads: 0 };
	const log = { problems: [], analyses: [], applied: [], found: [], asked: 0 };
	const units = chars.map((c) => ({ cells: [c, 'S'], kind: 'letter' }));
	const optimizer = fakeOptimizer({ units, gainOf, cost, clock, log });
	const engine = fakeEngine(log);
	const window = {
		LAYOUT_ANALYSIS_INFO: { t: say, format: (value, digits) => value.toFixed(digits) },
		LAYOUT_OPTIMIZER: optimizer,
		LAYOUT_ANALYSIS: engine
	};
	const swaps = load('board/best_swaps.js', 'LAYOUT_ANALYSIS_SWAPS', {
		window,
		document,
		KEY_LEGEND: load('../_generated/key_legend.js', 'KEY_LEGEND', {}),
		setTimeout: (callback) => timers.push(callback),
		performance: {
			now() {
				// A search that never ends fails here rather than hang the run.
				if (++clock.reads > 10000) throw new Error('the search does not end');
				return clock.now;
			}
		}
	});
	const box = document.createElement('section');
	document.body.append(box);
	box.append('old content');
	const given = { layout: 'layout', tables: 'tables', analysis: 'analysis' };
	const options = {
		context: () => {
			log.asked += 1;
			return context === undefined ? given : context(log.asked);
		},
		onApply: (codes) => log.applied.push(codes)
	};
	if (prefix) options.prefix = prefix;
	if (onFound) options.onFound = (found) => log.found.push(found);
	const block = swaps.mount(box, options);
	const $ = (selector) => box.querySelector(selector);
	const view = viewOf(box);
	const { tick, flush } = runner(timers);
	return { document, box, block, view, log, timers, tick, flush, optimizer, window, given, $ };
}

/** Which of the run button, stop button and bar are shown. */
const controls = ({ view }) => [!view.run.hidden, !view.stop.hidden, !view.bar.hidden];
const IDLE = [true, false, false];
const BUSY = [false, true, true];

module.exports = { setup, word, controls, IDLE, BUSY };
