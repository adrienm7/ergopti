// tools/build/site/site-layout-library.cjs

/**
 * ==============================================================================
 * MODULE: Layout Library of the Published Typing Pages
 * DESCRIPTION:
 * « Essayer » and the typing trainer type with one layout at a time, yet read
 * the analysis data whole: 1.9 MB, 220 KB compressed, of which the keys of the
 * library's 811 other layouts are 173. The site gives these pages the same data
 * with those layouts named only, and the keys in a script loaded once, when
 * one of them is chosen (library_layouts.js).
 *
 * FEATURES & RATIONALE:
 * 1. Made when the site is built, never committed: both files are derived from
 *    the generated analysis data.
 * 2. The registry's layouts and the references stay whole: the default ones
 *    type without a second load.
 * 3. The analysis pages keep the whole file: they score every layout.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');

/** The pages that type with one layout at a time. */
const TYPING_PAGES = Object.freeze(['ergotype', 'layout_try']);
const FOLDER = 'ui/layout_analysis/_generated';
const WHOLE = 'analysis_data.js';
const NAMED = 'analysis_data_named.js';
const LAYOUTS = 'layout_library.js';
/** The origin of the layouts a visitor seldom picks. */
const DEFERRED_ORIGIN = 'library';

/**
 * The analysis data in two scripts.
 * @param {object} data LAYOUT_ANALYSIS_DATA.
 * @returns {{named: string, layouts: string}} The data with the deferred
 *   layouts named only, and the script that completes them.
 */
function splitLibrary(data) {
	const deferred = data.layouts.filter((layout) => layout.origin === DEFERRED_ORIGIN);
	const named = {
		...data,
		// Read from a page's folder, beside layout_analysis/.
		layouts_script: `../layout_analysis/_generated/${LAYOUTS}`,
		layouts: data.layouts.map((layout) =>
			layout.origin === DEFERRED_ORIGIN
				? { id: layout.id, name: layout.name, origin: layout.origin }
				: layout
		)
	};
	return {
		named: `var LAYOUT_ANALYSIS_DATA = ${JSON.stringify(named)};\n`,
		layouts: `LAYOUT_ANALYSIS_LIBRARY.fill(${JSON.stringify(deferred)});\n`
	};
}

/**
 * The files the split adds to or changes in the published shared tree.
 * @param {function(string): string} markupOf A page's published markup.
 * @returns {Map<string, string>} Path below the shared tree → text.
 * @throws {Error} When a page does not load the analysis data exactly once.
 */
function layoutLibrary(markupOf) {
	const context = vm.createContext({});
	vm.runInContext(fs.readFileSync(shared(FOLDER, WHOLE), 'utf8'), context, { filename: WHOLE });
	const { named, layouts } = splitLibrary(context.LAYOUT_ANALYSIS_DATA);
	const out = new Map([
		[`${FOLDER}/${NAMED}`, named],
		[`${FOLDER}/${LAYOUTS}`, layouts]
	]);
	for (const page of TYPING_PAGES) {
		const parts = markupOf(page).split(`/${WHOLE}"`);
		if (parts.length !== 2)
			throw new Error(`site-layout-library: ${page} does not load ${WHOLE} once`);
		out.set(`ui/${page}/index.html`, parts.join(`/${NAMED}"`));
	}
	return out;
}

module.exports = { FOLDER, LAYOUTS, NAMED, TYPING_PAGES, layoutLibrary };
