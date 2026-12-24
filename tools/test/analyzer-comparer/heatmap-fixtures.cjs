// tools/test/analyzer-comparer/heatmap-fixtures.cjs

/**
 * ==============================================================================
 * MODULE: What the Heat Map Tests Share
 * DESCRIPTION:
 * A mounted Comparer with its latest results, the catalogue's words with their
 * values put in, and the readers of a table and of a list of choices.
 * ==============================================================================
 */

'use strict';

const { mount, strings, read } = require('../lib/comparer-mount.cjs');

const S = strings('en');

/** A catalogue string with its values put in. */
const say = (key, values = {}) =>
	Object.entries(values).reduce(
		(text, [name, value]) => text.split(`{${name}}`).join(String(value)),
		S[key]
	);

/**
 * Mounts a Comparer and follows its results.
 * @returns {Promise<object>} {page, $, E, INFO, KEYS, library, result, results,
 *   context, tableRows, options, run}.
 */
async function open(options) {
	const page = await mount(options);
	const E = read('LAYOUT_ANALYSIS');
	const latest = {};
	page.comparer.onResults((results, _tables, context) => {
		latest.results = results;
		latest.context = context;
	});
	const all = (id, selector) => [...page.$(id).querySelectorAll(selector)];
	return {
		page,
		$: page.$,
		E,
		INFO: read('window.LAYOUT_ANALYSIS_INFO'),
		KEYS: read('window.LAYOUT_KEYVIZ'),
		library: (id) => E.libraryLayouts().find((l) => l.id === id),
		results: () => latest.results,
		result: (id) => latest.results.find((r) => r.layout.id === id),
		context: () => latest.context,
		tableRows: (id) => all(id, 'tbody tr').map((tr) => [...tr.children].map((c) => c.textContent)),
		options: (id) => all(id, 'option').map((o) => o.value),
		optionWords: (id) => all(id, 'option').map((o) => o.textContent)
	};
}

/** Runs a test file's scenarios in turn on one page, then reads its warnings. */
async function run(name, options, scenarios) {
	const t = await open(options);
	for (const scenario of scenarios) await scenario(t);
	t.page.restoreConsole();
	require('node:assert/strict').deepEqual(t.page.warnings, []);
	console.log(`${name}: OK`);
}

module.exports = { say, run };
