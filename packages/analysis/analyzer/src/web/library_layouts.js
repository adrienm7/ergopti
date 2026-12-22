// packages/analysis/analyzer/src/web/library_layouts.js

/**
 * ==============================================================================
 * MODULE: Layouts of the Library, Whole or Named
 * DESCRIPTION:
 * The library holds over 800 layouts, nearly nine tenths of the analysis data.
 * A page that types with one layout at a time only needs the names of the
 * others for its list. On the site such a page is given them as names
 * (tools/build/site-layout-library.cjs), and this module completes them, all at
 * once, when one is chosen.
 *
 * FEATURES & RATIONALE:
 * 1. The app's windows keep whole layouts: some inline their scripts and could
 *    load nothing later. There every layout is whole and nothing is loaded.
 * 2. The layouts are completed in place, so the lists and maps a page built
 *    from them stay right.
 * 3. A failed load is told to the caller and tried again at the next choice.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page.
// eslint-disable-next-line no-unused-vars
var LAYOUT_ANALYSIS_LIBRARY = (function () {
	'use strict';

	let loading = null;

	/**
	 * Whether a layout's keys are there, not only its name.
	 * @param {{rows?: object}} layout
	 * @returns {boolean}
	 */
	function isWhole(layout) {
		return Boolean(layout.rows);
	}

	/** Loads the script that completes the layouts, once for every caller. */
	function load() {
		loading ??= new Promise((resolve, reject) => {
			const src = window.LAYOUT_ANALYSIS_DATA.layouts_script;
			if (!src) throw new Error('library layouts: a layout has no keys and no script to load');
			const node = document.createElement('script');
			node.src = src;
			node.onload = resolve;
			node.onerror = () => {
				node.remove();
				loading = null;
				reject(new Error(`library layouts: ${src} did not load`));
			};
			document.head.append(node);
		});
		return loading;
	}

	/**
	 * Completes a layout of the library.
	 * @param {{id: string}} layout - An entry of LAYOUT_ANALYSIS_DATA.layouts.
	 * @returns {Promise<object>} The same layout, whole.
	 */
	async function complete(layout) {
		if (isWhole(layout)) return layout;
		await load();
		if (!isWhole(layout)) throw new Error(`library layouts: ${layout.id} has no keys`);
		return layout;
	}

	/** Starts the load before a choice is made, when the list is about to be used. */
	function prepare() {
		if (window.LAYOUT_ANALYSIS_DATA.layouts.every(isWhole)) return;
		// The choice that needs the layouts loads them again and says the failure.
		load().catch(() => {});
	}

	/**
	 * Gives the layouts their missing parts; called by the script load() adds.
	 * @param {Array<{id: string}>} whole
	 */
	function fill(whole) {
		const named = new Map(window.LAYOUT_ANALYSIS_DATA.layouts.map((entry) => [entry.id, entry]));
		for (const layout of whole) Object.assign(named.get(layout.id), layout);
	}

	return Object.freeze({ isWhole, complete, prepare, fill });
})();
