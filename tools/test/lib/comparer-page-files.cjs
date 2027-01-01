// tools/test/lib/comparer-page-files.cjs

/**
 * ==============================================================================
 * MODULE: Files of the Comparer's Page
 * DESCRIPTION:
 * The scripts the Comparer's page loads, in the order it loads them, and the
 * markup its three files write once each is placed in the frame.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');

const PAGE_DIR = shared('ui', 'layout_analysis');
const SCRIPTS = [
	// The website's accessibility settings, before the page paints.
	'../a11y_prefs.js',
	'../page_locale.js',
	// The theme the site's visitor chose (theme_choice.js), before the first paint.
	'../theme_choice.js',
	// The product names fill the catalogue as i18n.js loads it.
	'../_generated/identifiers.js',
	'../i18n.js',
	'../host_bridge.js',
	// The shared key legend formatter (dead keys as their bare accent).
	'../_generated/key_legend.js',
	'_generated/analysis_data.js',
	'analysis_engine.js',
	'analyser_scores.js',
	'comparer/analyser_tab.js',
	'info_popover.js',
	// The « Undo » line of the restore buttons and the fingering reset.
	'undo_offer.js',
	'../edit_history.js',
	// The one keyboard renderer and the Studio's adapter to it.
	'../_generated/keyviz_bundle.js',
	'board/keyviz_board.js',
	'fingering_editor.js',
	'../layout_composer/_generated/composer_data.js',
	'../layout_composer/composer_model.js',
	'../layout_editor/toml_prelude.js',
	'../vendor/smol-toml.js',
	'layout_formats.js',
	'readers/layout_us_keys.js',
	'readers/layout_formats_keyman.js',
	'readers/layout_formats_system.js',
	'readers/layout_formats_touch.js',
	'readers/layout_formats_firmware.js',
	// The PDF text reader corpus_files.js calls.
	'readers/pdf_text.js',
	// The hotstring sections and the transform of the shortcut option,
	// which corpus_files.js and the Comparer read.
	'_generated/hotstring_catalogue.js',
	'shortcut_typing/forward_typing.js',
	'shortcut_typing/shortcut_typing.js',
	// The option's logic and markup, shared with the editor's panel and the Optimiser.
	'shortcut_typing/shortcut_option.js',
	// The slices the Comparer and the editor's panel score the library in.
	'../page_turn.js',
	'corpus_files.js',
	// The score settings every Studio score reads (the Comparer's own, shared).
	'score_settings.js',
	// The overview's worst n-grams, shared with the editor panel.
	'board/worst_groups.js',
	// The heatmaps' PNG and SVG downloads, shared with the editor's board.
	'board/board_image.js',
	// The frame of tabs, search and answers the metrics windows share.
	'../dom_utils.js',
	'../answer_drawing.js',
	'../answer_charts.js',
	'../answer_page.js',
	'comparer/tabs_markup.js',
	'comparer/shared_view.js',
	'comparer/sheets_markup.js',
	'comparer/views_markup.js',
	'comparer/markup.js',
	'comparer/answers.js',
	'comparer_page.js'
];

/** The Comparer's markup as mounted: its sheets and its views in their places. */
function comparerMarkup() {
	const read = (name) => fs.readFileSync(path.join(PAGE_DIR, 'comparer', `${name}.js`), 'utf8');
	const place = (frame, slot, file) => {
		if (!frame.includes(slot)) throw new Error(`comparer/markup.js places no ${slot}`);
		return frame.replace(slot, () => read(file));
	};
	const page = { window: {} };
	vm.runInNewContext(read('tabs_markup'), page);
	const tabs = "${window.LAYOUT_ANALYSIS_TABS('la', null)}";
	if (!read('markup').includes(tabs)) throw new Error('comparer/markup.js places no tabs');
	const bar = read('markup').replace(tabs, () => page.window.LAYOUT_ANALYSIS_TABS('la', null));
	const sheets = place(bar, '${window.LAYOUT_ANALYSIS_SHEETS}', 'sheets_markup');
	return place(sheets, '${window.LAYOUT_ANALYSIS_VIEWS}', 'views_markup');
}

module.exports = { SCRIPTS, comparerMarkup };
