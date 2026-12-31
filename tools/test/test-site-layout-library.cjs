// tools/test/test-site-layout-library.cjs

/**
 * ==============================================================================
 * TEST: Layout Library of the Published Typing Pages
 * DESCRIPTION:
 * On the site « Essayer » and the trainer read most of the library's layouts as
 * names, and their keys when one is chosen (site-layout-library.cjs). A layout
 * lost or changed on the way would type wrong characters on the published site
 * only, where no page test runs.
 *
 * WHAT IT PROVES:
 * 1. the named data completed by the second script is the analysis data, every
 *    layout of it, in the same order and in place;
 * 2. the page's list has what it shows before that: every id, name and origin;
 * 3. a layout whole from the start needs no load, a layout without keys and
 *    without a script to load is an error;
 * 4. the published pages load the named data and nothing else changes, and the
 *    first load stays within its budget.
 * Run in a browser by studio-try.playwright.cjs (library-on-demand.cjs).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const zlib = require('node:zlib');
const { shared } = require('../lib/paths.cjs');
const {
	FOLDER,
	LAYOUTS,
	NAMED,
	TYPING_PAGES,
	layoutLibrary
} = require('../build/site/site-layout-library.cjs');

// Compressed share of the analysis data a typing page loads first (0.25 today).
const FIRST_LOAD_BUDGET = 0.35;

const read = (...parts) => fs.readFileSync(shared(...parts), 'utf8');
const plain = (value) => JSON.parse(JSON.stringify(value));

/** Runs scripts as a page would, in one global. */
function run(...texts) {
	const context = vm.createContext({});
	context.window = context;
	for (const text of texts) vm.runInContext(text, context);
	return context;
}

const markupOf = (page) => read('ui', page, 'index.html');
const files = layoutLibrary(markupOf);
const wholeText = read(FOLDER, 'analysis_data.js');
const loader = read('ui', 'layout_analysis', 'board', 'library_layouts.js');
const named = files.get(`${FOLDER}/${NAMED}`);
const whole = plain(run(wholeText).LAYOUT_ANALYSIS_DATA);

(async () => {
	// 2. The list, before anything is chosen
	const page = run(named, loader);
	const data = page.LAYOUT_ANALYSIS_DATA;
	const listed = ({ id, name, origin }) => ({ id, name, origin });
	assert.deepEqual(plain(data.layouts.map(listed)), whole.layouts.map(listed));
	const isWhole = page.LAYOUT_ANALYSIS_LIBRARY.isWhole;
	const deferred = data.layouts.filter((layout) => !isWhole(layout));
	assert.ok(deferred.length > whole.layouts.length / 2, `only ${deferred.length} layouts deferred`);
	assert.ok(deferred.every((layout) => layout.origin === 'library'));

	// 1. Completed in place
	const kept = deferred[0];
	vm.runInContext(files.get(`${FOLDER}/${LAYOUTS}`), page);
	assert.ok(data.layouts.every(isWhole));
	assert.ok(isWhole(kept), 'the entry a page already holds is the one completed');
	const { layouts_script: script, ...completed } = plain(data);
	assert.equal(script, `../layout_analysis/_generated/${LAYOUTS}`);
	assert.deepEqual(completed, whole);

	// 3. Nothing to load in the app, and never a silent half layout
	const app = run(wholeText, loader);
	const first = app.LAYOUT_ANALYSIS_DATA.layouts.at(-1);
	assert.equal(await app.LAYOUT_ANALYSIS_LIBRARY.complete(first), first);
	app.LAYOUT_ANALYSIS_LIBRARY.prepare();
	await assert.rejects(app.LAYOUT_ANALYSIS_LIBRARY.complete({ id: 'half' }), /no script to load/);

	// 4. The published pages
	assert.equal(files.size, TYPING_PAGES.length + 2);
	for (const id of TYPING_PAGES)
		assert.equal(
			files.get(`ui/${id}/index.html`).replace(`/${NAMED}"`, '/analysis_data.js"'),
			markupOf(id)
		);
	assert.throws(() => layoutLibrary(() => '<html></html>'), /does not load analysis_data.js once/);
	const size = (text) => zlib.gzipSync(text).length;
	const share = size(named) / size(wholeText);
	assert.ok(share < FIRST_LOAD_BUDGET, `the named data is ${share.toFixed(2)} of the whole`);
	console.log(
		`test-site-layout-library: ${deferred.length} layouts on demand, ${share.toFixed(2)} of the data first.`
	);
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
