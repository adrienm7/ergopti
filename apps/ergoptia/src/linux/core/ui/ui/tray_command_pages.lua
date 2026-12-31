--- core/ui/ui/tray_command_pages.lua

--- ==============================================================================
--- MODULE: Tray Command Pages (Linux)
--- DESCRIPTION:
--- The page each tray command opens, by manifest command id. The webview manager
--- grays a row whose page cannot open, and its tests hold every page here to a
--- registered one.
--- ==============================================================================

local COMMAND = require("settings.engine.keys").COMMAND

return {
	about_changelog = "changelog",
	config_folder = "paths_editor",
	edit_nav_layer = "layout_editor_window",
	ergopti_studio = "layout_editor_window",
	hotstrings_config_window = "hotstrings_config_window", -- config-key-literal-ok: the page directory, named like its row
	layout_manager = "layout_manager", -- config-key-literal-ok: the page directory, named like its row
	llm_model_selector = "model_browser",
	personal_hotstring_open_editor = "hotstring_editor",
	personal_hotstring_import = "hotstring_editor",
	setup_wizard = "onboarding",
	show_apps = "metrics_apps",
	show_typing = "metrics_typing",
	[COMMAND.TYPING_TRAINER] = "ergotype",
	[COMMAND.KEYBOARD_MAP] = "keyboard_map", -- config-key-literal-ok: the page directory, named like its row
	[COMMAND.HOME_ROW_OPEN] = "home_row", -- config-key-literal-ok: the page directory, named like its table
	[COMMAND.KEYBOARDS_EDITOR_OPEN] = "keyboards_editor",
	[COMMAND.HOTSTRING_PALETTE_OPEN] = "hotstring_palette",
	[COMMAND.LEARNED_WORDS_OPEN] = "learned_words",
	[COMMAND.DESKTOP_WIDGETS_ADD] = "widgets",
	[COMMAND.DESKTOP_WIDGETS_OPEN] = "widgets",
	[COMMAND.GIF_SEARCH_OPEN] = "gif_search",
	[COMMAND.CLIPBOARD_HISTORY_OPEN] = "clipboard_history",
	[COMMAND.SHORTCUT_SEQUENCES_OPEN] = "shortcut_sequences_editor",
}
