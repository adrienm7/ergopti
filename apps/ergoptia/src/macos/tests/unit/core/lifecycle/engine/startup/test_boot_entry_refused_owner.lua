--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_refused_owner.lua

--- ==============================================================================
--- MODULE: Post-onboarding Refusal Tests
--- DESCRIPTION:
--- Every owner of the input path that refuses to commit ends the boot through
--- the controlled exit, names why, and never publishes the driver as ready.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local COORDINATOR = "core.lifecycle.engine.shutdown.termination_coordinator"
local KEYMAP = "hotstrings.engine.expander"
local DYNAMIC = "hotstrings.engine.dynamic"
local ENGINE = "keyboard.engine"
local SHORTCUTS = "shortcuts.engine"

local function refuse() return false end

--- Each owner, the field that refuses and what the report says.
local CASES = {
	{ said = "input subsystem pre-start did not commit", modules = { [SHORTCUTS] = { start = refuse } } },
	{ said = "input subsystem pre-start did not commit",
		modules = { [SHORTCUTS] = { start_script_control = refuse } } },
	{ said = "pause-owner registration did not commit",
		modules = { ["ai.engine.local_servers.mlx_deps_checker"] = { configure_pause_owner = refuse } } },
	{ said = "pause-owner registration did not commit",
		modules = { ["ai.engine.ollama.deps_checker"] = { configure_pause_owner = refuse } } },
	{ said = "hotstring override owner did not initialize",
		modules = { ["hotstrings.engine.catalogue.config"] = { init = refuse } } },
	{ said = "typed-language settings did not commit",
		modules = { [KEYMAP] = { set_language_settings = refuse } } },
	{ said = "dynamic_hotstrings.start did not commit", modules = { [DYNAMIC] = { start = refuse } } },
	{ said = "programmable-hotstring interval did not commit",
		modules = { [DYNAMIC] = { set_user_code_time_activation = refuse } } },
	{ said = "personal-info preference did not commit", modules = { [DYNAMIC] = { set_enabled = refuse } } },
	{ said = "personal-info preference did not commit",
		modules = { [DYNAMIC] = { set_enabled = function() return true end,
			is_enabled = function() return false end } } },
	{ said = "choice catalogue did not publish",
		modules = { ["hotstrings.engine.matcher.choice_catalogue"] = { publish = refuse } } },
	{ said = "legacy hotstring section settings could not be migrated",
		modules = { [KEYMAP] = { migrate_legacy_section_settings = refuse } } },
	{ said = "canonical hotstring preferences did not commit",
		modules = { [KEYMAP] = { apply_hotstring_preferences = refuse } } },
	{ said = "keymap.start did not commit", modules = { [KEYMAP] = { start = refuse } } },
	{ said = "dictionary settings did not commit",
		modules = { [KEYMAP] = { set_dictionary_settings = refuse } } },
	{ said = "set_script_chords_source did not commit",
		modules = { [ENGINE] = { set_script_chords_source = refuse } } },
	{ said = "set_game_apps_source did not commit", modules = { [ENGINE] = { set_game_apps_source = refuse } } },
	{ said = "set_caps_lock_level_source did not commit",
		modules = { [ENGINE] = { set_caps_lock_level_source = refuse } } },
	{ said = "set_virtual_keyboard_source did not commit",
		modules = { [ENGINE] = { set_virtual_keyboard_source = refuse } } },
	{ said = "karabiner.init did not commit", modules = { [ENGINE] = { init = refuse } } },
	{ said = "menu.start did not commit", modules = { ["menu.ui"] = { start = function() return nil end } } },
	{ said = "file-watcher startup did not commit",
		modules = { ["core.fs.engine.file_watchers"] = { start = refuse } } },
}

helpers.describe("an input owner refuses during boot", function()
	for index, case in ipairs(CASES) do
		helpers.it(string.format("ends the boot: %s (%d)", case.said, index), function()
			local world = World.booted({ modules = case.modules })
			local request = world:calls(COORDINATOR .. ".request_exit")[1]
			helpers.assert_eq(request[2], 70)
			helpers.assert_contains(request[1], "runtime_failure_boot_")
			helpers.assert_contains(request[1], case.said)
			local report = world:calls("diagnostics.adapters.boot_fatal.report")[1]
			helpers.assert_contains(report[2], case.said)
			helpers.assert_eq(report[3], "i18n:dialog.fatal_error.cannot_start")
			helpers.assert_eq(world:logged("info", "boot SUCCESSFUL"), nil)
			for _, args in ipairs(world:calls("core.fs.adapters.storage.set")) do
				if args[1] == "boot_ready" then helpers.assert_eq(args[2], false) end
			end
		end)
	end

	helpers.it("rolls the shortcut owners back when the panic button does not start", function()
		local world = World.booted({ modules = { [SHORTCUTS] = { start_script_control = refuse } } })
		helpers.assert_true(world:called(SHORTCUTS .. ".stop_script_control"))
		helpers.assert_true(world:position(SHORTCUTS .. ".stop_script_control")
			< world:position(SHORTCUTS .. ".pause_bindings"), "the failing step is cleaned first")
	end)

	helpers.it("says when no tray menu exists", function()
		local world = World.booted({ modules = { ["menu.ui"] = { start = function() return nil end } } })
		helpers.assert_true(world:logged("error", "no tray menu is available") ~= nil)
		helpers.assert_eq(world:called("core.fs.engine.file_watchers.start"), false)
	end)
end)
