// tools/test/analyzer-comparer/layouts-helpers.cjs

/**
 * ==============================================================================
 * MODULE: Layout And Text Scenarios' Helpers
 * DESCRIPTION:
 * What the layouts-*.test.cjs files share: the English strings, the cut-down
 * generated data, layouts in the library shape and readers of the list.
 *
 * FEATURES & RATIONALE:
 * 1. The library and the built-in corpora are cut to a few: a mount of the
 *    whole catalogue costs a second more and no behaviour here needs it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { strings, read } = require('../lib/comparer-mount.cjs');

const EN = strings('en');
const say = (key, values = {}) =>
	EN[`layout_analysis.${key}`].replace(/\{(\w+)\}/g, (all, name) => String(values[name]));

const KEPT = ['bepo', 'ergol', 'ergopti', 'qwerty', 'azerty', 'colemak'];
const BUILTINS = ['fr_swann', 'en_subtitles_words', 'code_python', 'en_carroll_alice'];
let whole = null;

/** Cuts the generated data before the page reads it. */
function trim(corpora = BUILTINS) {
	const data = read('LAYOUT_ANALYSIS_DATA');
	if (!whole) whole = data.corpora;
	data.layouts = data.layouts.filter((entry) => KEPT.includes(entry.id));
	data.corpora = whole.filter((corpus) => corpora.includes(corpus.id));
}

/** A layout in the library shape, on QWERTY's keys. */
function layout(id, name, more = {}) {
	const qwerty = read('LAYOUT_ANALYSIS')
		.libraryLayouts()
		.find((entry) => entry.id === 'qwerty');
	return { id, name, rows: JSON.parse(JSON.stringify(qwerty.rows)), ...more };
}

/** Saves layouts as imported from files on an earlier visit. */
function keepImported(page, list) {
	const key = read('window.LAYOUT_ANALYSIS_FILES.SETTINGS_KEY');
	const saved = JSON.parse(page.localStorage.getItem(key));
	page.localStorage.setItem(key, JSON.stringify({ ...saved, imported: list }));
}

const names = (page) => page.all('.la-layout-name').map((node) => node.textContent);

/** The list's item of a layout's name. */
function item(page, name) {
	const found = page
		.all('.la-layout-item')
		.find((node) => node.querySelector('.la-layout-name').textContent === name);
	assert.ok(found, `no listed layout ${name}`);
	return found;
}

const box = (page, name) => item(page, name).querySelector('.la-layout input');

/** What the last ranking the page published holds. */
function ranking(page) {
	const seen = { ids: [], names: [], tables: null, times: 0 };
	page.comparer.onResults((results, tables) => {
		seen.ids = results.map((result) => result.layout.id).sort();
		seen.names = results.map((result) => result.layout.name).sort();
		seen.tables = tables;
		seen.times++;
	});
	return seen;
}

/** Runs the scenarios in order; any failure ends the process with its stack. */
function run(name, scenarios) {
	(async () => {
		for (const scenario of scenarios) await scenario();
		console.log(`analyzer-comparer/${name}: OK`);
		// A scenario's debounce or observer must not hold the process open.
		process.exit(0);
	})().catch((error) => {
		process.stderr.write(`${error.stack}\n`);
		process.exit(1);
	});
}

module.exports = {
	say,
	KEPT,
	BUILTINS,
	trim,
	layout,
	keepImported,
	names,
	item,
	box,
	ranking,
	run
};
