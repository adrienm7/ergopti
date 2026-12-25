// tools/test/analyzer-comparer/analysers-view.cjs

/**
 * ==============================================================================
 * MODULE: Other Analysers View Harness
 * DESCRIPTION:
 * Stands a scorer, a finger model and a clock the tests control in for the
 * page's own, and attaches comparer/analyser_tab.js to a Comparer they feed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, strings, dom } = require('../lib/comparer-mount.cjs');

const EN = strings('en');
const word = (key) => EN[`layout_analysis.analysers.${key}`];
const fill = (key, values) =>
	window.LAYOUT_ANALYSIS_INFO.t(`layout_analysis.analysers.${key}`, values);
const computing = (done, total) => fill('computing', { done, total });

// ===================================
// ===== 1/ The collaborators ========
// ===================================

// Three analysers of the real sources (the « i » buttons need them): one that
// is better higher, one lower, one with statistics and no score.
const ANALYSERS = [
	{ id: 'kla', name: 'High', better: 'higher', unit: '%', digits: 1, headline: [] },
	{ id: 'carpalx', name: 'Low', better: 'lower', unit: 'points', digits: 2, headline: [] },
	{ id: 'a200', name: 'Stats', better: 'none', unit: '%', digits: 2, headline: ['sfb', 'roll'] }
];
const PARTS_PER_LAYOUT = ANALYSERS.length * 2;

const world = {
	calls: [],
	queue: [],
	clock: 0,
	// The time one score takes, by call number.
	cost: () => 0,
	profiles: {},
	asked: [],
	changes: []
};

function installCollaborators() {
	window.LAYOUT_ANALYSER_SCORES = {
		analysers: () => ANALYSERS,
		fidelity: (id, tables) => tables.fidelity[id],
		score(id, layout, tables, options) {
			world.clock += world.cost(world.calls.length);
			world.calls.push({ id, layout, tables, options });
			return layout.scores[id][options.fingering];
		}
	};
	window.LAYOUT_ANALYSIS_FINGERING = {
		current: (keyboard) => {
			world.asked.push(keyboard);
			return world.profiles[keyboard] || null;
		},
		onChange: (fn) => world.changes.push(fn)
	};
	window.requestIdleCallback = (fn) => world.queue.push(fn);
	window.ERGOPTI_PAGE_TURN = { SLICE_MS: 16 };
	performance.now = () => world.clock;
}

/** Runs one idle slice and returns how many scores it computed. */
function slice() {
	const before = world.calls.length;
	world.queue.shift()();
	return world.calls.length - before;
}

function drain() {
	for (let turn = 0; world.queue.length > 0; turn++) {
		assert.ok(turn < 5000, 'the scoring never ends');
		slice();
	}
}

/**
 * A compared layout: per analyser the official and custom values; a statistics
 * analyser's parts follow the same number.
 */
function layout(id, high, low, fidelity = {}) {
	const result = (analyser, value) => ({
		value: analyser === 'a200' ? null : value,
		parts: { sfb: value, roll: value + 1 },
		fidelity: fidelity[analyser] || 'exact'
	});
	const pair = (analyser, values) => ({
		official: result(analyser, [].concat(values)[0]),
		custom: result(analyser, [].concat(values).at(-1))
	});
	return {
		id,
		name: `Name ${id}`,
		scores: { kla: pair('kla', high), carpalx: pair('carpalx', low), a200: pair('a200', 5) }
	};
}

const TABLES = { fidelity: { kla: 'exact', carpalx: 'close', a200: 'approximate' } };

/** A mounted view over a Comparer the test feeds. */
function open(options = {}) {
	Object.assign(world, { calls: [], queue: [], clock: 0, cost: () => 0, changes: [], asked: [] });
	const container = document.createElement('section');
	container.hidden = true;
	document.body.append(container);
	let listener = null;
	let scored = 0;
	const comparer = {
		onResults: (fn) => {
			listener = fn;
		}
	};
	const observed = globalThis.mounted.observers.length;
	const tab = window.LAYOUT_ANALYSER_TAB.attach(container, {
		comparer,
		onScored: () => scored++,
		...options
	});
	const entry = globalThis.mounted.observers[observed];
	const view = {
		tab,
		container,
		entry,
		scored: () => scored,
		one: (selector) => container.querySelector(selector),
		all: (selector) => Array.from(container.querySelectorAll(selector)),
		status: () => container.querySelectorAll('p')[2].textContent,
		intro: () => container.querySelectorAll('p')[0].textContent,
		caption: () => container.querySelectorAll('p')[1].textContent,
		show: (...intersecting) =>
			entry.observer.callback(intersecting.map((isIntersecting) => ({ isIntersecting }))),
		/** Sends a comparison of these layouts, ranked in the order given. */
		compare(layouts, { tables = TABLES, keyboard = 'iso', own = {}, ranks, map } = {}) {
			const results = layouts.map((l, i) => ({ layout: l, rank: ranks ? ranks[i] : i + 1 }));
			listener(results, tables, {
				keyboard,
				layouts: map || new Map(layouts.map((l) => [l.id, l])),
				tablesOf: (r) => own[r.layout.id] || tables || TABLES
			});
			return results;
		},
		names: () => view.all('tbody th').map((th) => th.textContent),
		/** A layout's cells: kla official, kla custom, carpalx…, a200… */
		cells(id) {
			const row = view
				.all('tbody tr')
				.find((tr) => tr.querySelector('th').textContent === `Name ${id}`);
			return Array.from(row.querySelectorAll('td'));
		},
		sortButton: (key) => view.one(`button[data-sort="${key}"]`),
		sorted: () =>
			view
				.all('th[aria-sort]')
				.map((th) => `${th.querySelector('button').dataset.sort} ${th.getAttribute('aria-sort')}`),
		choose(value) {
			const select = view.one('select');
			select.value = value;
			select.dispatchEvent(new dom.Event('change', { bubbles: true }));
		}
	};
	return view;
}

/** A view shown and fully scored. */
function scoredView(layouts, options) {
	const view = open();
	view.show(true);
	drain();
	view.compare(layouts, options);
	drain();
	return view;
}

/** Mounts the page, then stands the test's collaborators in for its own. */
async function start() {
	globalThis.mounted = await mount({ width: 0 });
	installCollaborators();
}

/** Mounts, runs each scenario in turn and reports. */
function run(name, scenarios) {
	start()
		.then(() => {
			for (const scenario of scenarios) scenario();
			console.log(`${name}: ok`);
		})
		.catch((error) => {
			console.error(error);
			process.exit(1);
		});
}

module.exports = {
	ANALYSERS,
	PARTS_PER_LAYOUT,
	TABLES,
	word,
	fill,
	computing,
	world,
	drain,
	slice,
	layout,
	open,
	scoredView,
	run
};
