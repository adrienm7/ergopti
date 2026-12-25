// tools/test/analyzer-comparer/host-helpers.cjs

/**
 * ==============================================================================
 * MODULE: Small Comparer for the Host Tests
 * DESCRIPTION:
 * Mounts the Comparer on a five-layout library, so the tests of its controls,
 * frame and start mount it many times without paying for the whole library.
 * ==============================================================================
 */

'use strict';

const harness = require('../lib/comparer-mount.cjs');

const OTHERS = ['bepo', 'ergol', 'qwerty'];

// The product's own layout, the one family with a twin per board, as the
// library names it; filled when the first page opens.
const own = {};

/** Reads the two layouts of that family from the library. */
function findOwn(library) {
	const iso = library.find(
		(layout) =>
			layout.id === layout.family &&
			layout.geometry === 'iso' &&
			library.some((other) => other.family === layout.family && other.geometry === 'ansi')
	);
	const ansi = library.find((other) => other.family === iso.family && other.geometry === 'ansi');
	Object.assign(own, { id: iso.id, name: iso.name, ansiId: ansi.id, ansiName: ansi.name });
}

let whole = null;

/** harness.mount, on the five layouts kept. */
function open(options = {}) {
	return harness.mount({
		...options,
		before(page) {
			const E = harness.read('LAYOUT_ANALYSIS');
			if (!whole) {
				whole = E.libraryLayouts();
				findOwn(whole);
				const kept = OTHERS.concat([own.id, own.ansiId]);
				E.libraryLayouts = () => whole.filter((layout) => kept.includes(layout.id));
			}
			indexIds(page.document);
			if (options.before) options.before(page);
		}
	});
}

/**
 * The page looks its elements up by id at every draw: the small DOM's scan of
 * the whole tree is kept for the first look only, while the element stays put.
 */
function indexIds(document) {
	const scan = document.getElementById.bind(document);
	let known = new Map();
	const fits = (element, id) =>
		Boolean(element) && element.isConnected && element.getAttribute('id') === id;
	document.getElementById = (id) => {
		const kept = known.get(id);
		if (fits(kept, id)) return kept;
		// One walk indexes every id, so the next first look costs nothing.
		known = new Map();
		for (const element of document.descendants()) {
			const own = element.getAttribute('id');
			if (own !== null && !known.has(own)) known.set(own, element);
		}
		return known.get(id) || scan(id);
	};
}

/** A locale string with its {placeholders} filled. */
function words(strings, key, values = {}) {
	const text = strings[key];
	if (typeof text !== 'string') throw new Error(`no string ${key}`);
	return text.replace(/\{(\w+)\}/g, (all, name) => (name in values ? String(values[name]) : all));
}

const S = harness.strings('en');
/** An English string of the page, its {placeholders} filled. */
const tr = (key, values) => words(S, key, values);

/** Counts the comparisons and keeps the last one. */
function watch(page) {
	const seen = { count: 0 };
	page.api.onResults((results, tables, context) => {
		seen.count++;
		Object.assign(seen, { results, tables, context });
	});
	return seen;
}

const names = (page) => page.all('.la-layout-name').map((node) => node.textContent);
const item = (page, name) =>
	page
		.all('.la-layout-item')
		.find((li) => li.querySelector('.la-layout-name').textContent === name);
/** Types into a field, as a reader does. */
const input = async (page, id, value) => {
	page.$(id).value = value;
	await page.fire(id, 'input');
};
const tick = async (page, id, on) => {
	page.$(id).checked = on;
	await page.fire(id, 'change');
};

/** A layout of the whole library, once a page was opened. */
const libraryEntry = (id) => whole.find((layout) => layout.id === id);

module.exports = {
	...harness,
	own,
	open,
	words,
	tr,
	watch,
	names,
	item,
	input,
	tick,
	libraryEntry
};
