// tools/test/analyzer-comparer/analysis-helpers.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Analysis Test Helpers
 * DESCRIPTION:
 * What the analysis tests share: a cut library, the page's clock, turns and
 * engine in the test's hands, the locales' words and the layout list's boxes.
 *
 * FEATURES & RATIONALE:
 * 1. The clock and the page's turns are the test's: each slice is observed, and
 *    the time a layout or a chart takes is stated, not measured.
 * 2. The library is cut to a few layouts: the page's behaviour is under test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { strings, read, dom } = require('../lib/comparer-mount.cjs');

/** The words of a locale, their placeholders filled. */
function stringsOf(locale) {
	const table = strings(locale);
	return (key, values = {}) =>
		table[`layout_analysis.${key}`].replace(/\{(\w+)\}/g, (all, name) =>
			name in values ? String(values[name]) : all
		);
}

// What a test sets to drive the page: the clock and its hooks.
const page_ = { time: 5000, layoutCost: 0, onTurn: null, analyseHook: null, analysed: [] };
const originals = {};

const libraryOf = (id) => originals.libraryLayouts().find((layout) => layout.id === id);

/** Cuts the library and takes over the clock, the turns and the engine. */
function harness(library) {
	const E = read('LAYOUT_ANALYSIS');
	if (!originals.analyse) {
		Object.assign(originals, {
			libraryLayouts: E.libraryLayouts,
			analyse: E.analyse,
			rescore: E.rescore,
			turn: window.ERGOPTI_PAGE_TURN
		});
		performance.now = () => page_.time;
	}
	E.libraryLayouts = () => originals.libraryLayouts().filter((l) => library.includes(l.id));
	E.analyse = (layout, tables, options) => {
		if (page_.analyseHook) page_.analyseHook(layout);
		page_.analysed.push({ id: layout.id, options });
		page_.time += page_.layoutCost;
		return originals.analyse(layout, tables, options);
	};
	window.ERGOPTI_PAGE_TURN = {
		SLICE_MS: originals.turn.SLICE_MS,
		nextTask: () => (page_.onTurn ? page_.onTurn() : originals.turn.nextTask())
	};
}

/** What a listener of the comparisons was last given. */
function follow(page) {
	const seen = { calls: 0 };
	page.api.onResults((results, tables, context) => {
		Object.assign(seen, { results, tables, context, status: page.text('la-status') });
		seen.calls++;
	});
	return seen;
}

const busy = (page) => [
	page.$('la-results').getAttribute('aria-busy'),
	page.$('la-results').classList.contains('la-busy')
];

/** Fires an event on a field without waiting for the page. */
function send(element, type) {
	element.dispatchEvent(new dom.Event(type, { bubbles: true }));
}

/** Changes a field and lets the page start, without waiting for its end. */
function change(page, id, value) {
	page.$(id).value = value;
	send(page.$(id), 'change');
}

/** Lets the page run a few turns of the event loop. */
async function turns(count) {
	for (let i = 0; i < count; i++) await new Promise((resolve) => setImmediate(resolve));
}

/** The box of a layout in the list, found by its name as a reader does. */
function boxOf(page, id) {
	const { name } = libraryOf(id);
	const label = Array.from(page.all('#la-layout-list label.la-layout')).find(
		(node) => node.querySelector('.la-layout-name').textContent === name
	);
	assert.ok(label, `the list has no ${name}`);
	return label.querySelector('input');
}

/** Ticks or unticks a layout of the list without waiting. */
function toggle(page, id, checked) {
	const box = boxOf(page, id);
	box.checked = checked;
	send(box, 'change');
}

/** Ticks or unticks a layout of the list and waits. */
async function tick(page, id, checked) {
	toggle(page, id, checked);
	await page.settle();
}

module.exports = {
	stringsOf,
	page_,
	originals,
	libraryOf,
	harness,
	follow,
	busy,
	send,
	change,
	turns,
	toggle,
	tick
};
