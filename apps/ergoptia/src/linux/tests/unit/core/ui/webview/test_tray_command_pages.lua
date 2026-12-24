--- tests/unit/core/ui/webview/test_tray_command_pages.lua

--- ==============================================================================
--- MODULE: Tray Command Pages
--- DESCRIPTION:
--- Which page each tray row opens. Other tests only hold that a named page
--- exists; a row pointing at another existing page would pass them.
--- ==============================================================================

local h = require("tests.helpers")
local Pages = h.load_module("core.ui.ui.tray_command_pages")
local COMMAND = require("settings.engine.keys").COMMAND

h.describe("tray command pages", function()
	h.it("opens the page each row announces", function()
		local expected = {
			about_changelog = "changelog",
			config_folder = "paths_editor",
			edit_nav_layer = "layout_editor_window",
			ergopti_studio = "layout_editor_window",
			hotstrings_config_window = "hotstrings_config_window", -- config-key-literal-ok: the page directory
			layout_manager = "layout_manager", -- config-key-literal-ok: the page directory
			llm_model_selector = "model_browser",
			personal_hotstring_open_editor = "hotstring_editor",
			personal_hotstring_import = "hotstring_editor",
			setup_wizard = "onboarding",
			show_apps = "metrics_apps",
			show_typing = "metrics_typing",
			[COMMAND.TYPING_TRAINER] = "ergotype",
			[COMMAND.KEYBOARD_MAP] = "keyboard_map", -- config-key-literal-ok: the page directory
			[COMMAND.HOTSTRING_PALETTE_OPEN] = "hotstring_palette",
			[COMMAND.SHORTCUT_SEQUENCES_OPEN] = "shortcut_sequences_editor",
		}
		h.assert_eq(Pages, expected)
	end)
end)
