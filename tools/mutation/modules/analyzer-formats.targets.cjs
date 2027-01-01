// tools/mutation/modules/analyzer-formats.targets.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Mutation Targets
 * DESCRIPTION:
 * The files of the lot analyzer-formats: for each, the prefix of its new test
 * files and the existing tests that load it.
 *
 * FEATURES & RATIONALE:
 * 1. The mutated path is the mount under common/ui/layout_analysis, byte for
 *    byte the package source: it is what every test loads.
 * 2. One file per Stryker run (MUTATION_TARGET), so a mutant only replays the
 *    tests that load its file.
 * ==============================================================================
 */

'use strict';

const PAGES = ['test-layout-comparer-page.cjs', 'test-layout-optimizer-page.cjs'];

/** One target: its script below layout_analysis and the existing tests loading it. */
const target = (script, ...existing) => ({
	script,
	tests: [`${script.split('/').pop().replace('.js', '')}.`],
	existing
});

module.exports = {
	layout_formats: target(
		'layout_formats.js',
		'test-layout-formats.cjs',
		'test-layout-context-keys.cjs',
		'test-layout-context-keys-all-sources.cjs',
		'test-layout-editor-levels.cjs',
		'test-layout-editor-model.cjs',
		'test-layout-jis-abnt.cjs'
	),
	layout_us_keys: target('readers/layout_us_keys.js', 'test-layout-formats.cjs'),
	layout_formats_keyman: target('readers/layout_formats_keyman.js'),
	layout_formats_system: target('readers/layout_formats_system.js'),
	layout_formats_touch: target('readers/layout_formats_touch.js'),
	layout_formats_firmware: target('readers/layout_formats_firmware.js'),
	layout_text_levels: target('readers/layout_text_levels.js', 'test-layout-editor-levels.cjs'),
	pdf_text: target('readers/pdf_text.js', 'test-mutation-targets.cjs'),
	corpus_files: target(
		'corpus_files.js',
		'test-mutation-targets.cjs',
		'test-corpus-office-files.cjs'
	),
	// Not the Comparer page nor the lab page turns tests: both grep the panel's source.
	analysis_panel: target(
		'analysis_panel.js',
		'test-layout-editor-levels.cjs',
		'test-layout-editor-target-exports.cjs',
		'test-cognitive-checks.cjs'
	),
	fingering_editor: target('fingering_editor.js', ...PAGES, 'test-keyboards-use-keyviz.cjs'),
	info_popover: target(
		'info_popover.js',
		'test-layout-manager-page.cjs',
		'test-lab-strings.cjs',
		'test-studio-try.cjs'
	),
	score_settings: target('score_settings.js'),
	undo_offer: target('undo_offer.js'),
	best_swaps: target('board/best_swaps.js'),
	board_image: target('board/board_image.js'),
	keyviz_board: target('board/keyviz_board.js'),
	library_layouts: target('board/library_layouts.js'),
	library_ranking: target('board/library_ranking.js'),
	published_ranking: target('board/published_ranking.js'),
	worst_groups: target('board/worst_groups.js'),
	shortcut_option: target('shortcut_typing/shortcut_option.js'),
	shortcut_typing_worker: target('shortcut_typing/shortcut_typing_worker.js')
};
