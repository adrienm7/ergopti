// tools/test/lib/webview-geometry-macos.cjs

/**
 * ==============================================================================
 * MODULE: The macOS Module Of Each Page
 * DESCRIPTION:
 * What test-webview-geometry-single-source.cjs reads on macOS: each page and the
 * module that opens it, which takes its size from the manifest.
 * ==============================================================================
 */

'use strict';

// id → module file (relative to apps/ergoptia/src/macos).
module.exports = {
	config_cleanup: 'settings/ui/cleanup.lua',
	emulation_picker: 'layouts/ui/emulation_picker.lua',
	hotstring_palette: 'hotstrings/ui/hotstring_palette.lua',
	clipboard_history: 'clipboard/ui/clipboard_history.lua',
	home_row: 'tap_hold/ui/home_row.lua',
	keyboards_editor: 'tap_hold/ui/keyboards_editor.lua',
	learned_words: 'dictionary/engine/learned_words_window.lua',
	widgets: 'metrics/ui/widgets/window.lua',
	gif_search: 'keyboard/engine/gifs/window.lua',
	shortcut_sequences_editor: 'shortcuts/ui/sequences_editor.lua',
	action_picker: 'shortcuts/ui/action_picker/init.lua',
	hotstrings_config_window: 'hotstrings/ui/hotstrings_config_window/init.lua',
	prompt_editor: 'ai/ui/prompt_editor/init.lua',
	changelog: 'updater/ui/changelog/init.lua',
	model_browser: 'ai/ui/model_browser/init.lua',
	hotstring_editor: 'hotstrings/ui/hotstring_editor/init.lua',
	personal_info_editor: 'hotstrings/ui/personal_info_editor/init.lua',
	onboarding: 'onboarding/ui/init.lua',
	paths_editor: 'settings/ui/menu/paths.lua',
	layout_manager: 'layouts/ui/layout_manager/init.lua',
	layout_editor_window: 'layouts/ui/layout_manager/init.lua',
	healthcheck: 'diagnostics/ui/healthcheck/core.lua',
	error_dialog: 'diagnostics/ui/error_dialog.lua',
	field_report: 'diagnostics/ui/field_check/field_report_window.lua',
	permission_dialog: 'onboarding/ui/permission_dialog/init.lua',
	download_window: 'updater/ui/download_window/init.lua',
	update_check: 'updater/ui/update_check.lua',
	user_workflows: 'shortcuts/ui/menu/user_workflows.lua',
	keep_awake_library: 'menu/ui/keep_awake_library.lua',
	ergotype: 'layouts/ui/ergotype.lua',
	keyboard_map: 'keyboard/ui/keyboard_map.lua',
	emoji_picker: 'keyboard/ui/emoji_picker.lua'
};
