// tools/test/support/metrics-table-mutation-heatmap.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Heatmap Fixture
 * DESCRIPTION:
 * The table page with its two heatmap containers, and what each key of a drawn
 * heatmap says: its popup's lines, its paint, its cap and its name.
 * ==============================================================================
 */

'use strict';

const { loadTablePage } = require('./metrics-table-mutation-page.cjs');

/** The lines of a popup's markup as a reader sees them. */
function popupLines(html) {
	return html
		.split(/<br>|<hr[^>]*>|<\/tr>/)
		.map((line) =>
			line
				.replace(/<\/td>/g, ' | ')
				.replace(/<[^>]+>/g, '')
				.replace(/&nbsp;/g, ' ')
				.replace(/\s+/g, ' ')
				.trim()
		)
		.filter(Boolean);
}

/**
 * Loads the page and records every key each heatmap hands to the keyboard.
 * @param {string} [os] The recording OS: mac, win or linux.
 */
function loadHeatmapPage(os) {
	const page = loadTablePage(os);
	const { context, node } = page;
	const drawn = new Map();
	const draw = context.heatmap_keyboard_html;
	context.heatmap_keyboard_html = (spec) => {
		drawn.set(spec.id, spec);
		return draw(spec);
	};
	for (const id of ['kc_heatmap_container', 'sfb_heatmap_container']) {
		const container = node(id);
		container.id = id;
		container.addEventListener = () => {};
	}
	const keyOf = (map, kc) => drawn.get(map).keys.get(String(kc));
	const lines = (map, kc) => popupLines(keyOf(map, kc).tip_html);
	return { ...page, drawn, keyOf, lines };
}

module.exports = { loadHeatmapPage, popupLines };
