--- tests/unit/diagnostics/adapters/test_tray_check_ports_mutants.lua

--- ==============================================================================
--- MODULE: Tray Check Ports Declaration Edges (Linux)
--- DESCRIPTION:
--- A declared entry that is not a row is drawn nowhere, and the logs switches
--- are those under the logs header only.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local LOGS = "menu.debug.header_logs"

--- The expectations over a declaration whose arrays are `arrays`.
local function expect_over(arrays)
	local top = {}
	for _, id in ipairs({ "suspend", "reload", "quit", "hotstrings", "shortcuts", "keyboard_layout",
		"configuration", "debug" }) do
		top[#top + 1] = { id = id, i18n = "top." .. id }
	end
	arrays.top_level = top
	arrays.configuration_menu = { { id = require("settings._generated.keys").COMMAND.READING_FONT, i18n = "font" } }
	local function echo(key) return key end
	local expect
	Doubles.with({
		["core.i18n.engine.i18n"] = { get = echo, section = echo },
		["menu.engine.manifest_menu"] = { get_array = function(name) return arrays[name] end },
		["menu.engine.tray_shortcut_hints"] = { ACTIONS = {} },
		["shortcuts.engine.script_chords"] = { hint_slot = function() return nil end },
		["menu.ui.builder.shortcut_hint"] = {},
		["core.logger.engine.level_setting"] = { is_detailed = function() return false end },
		["menu.engine.manifest_reader"] = { find_entry_by_path = echo },
		["settings.engine.scope.script_settings"] = { current = function() return {} end },
		["tray.adapters.menu"] = { INDICATOR_ID = "i" },
		["core.ui.engine.component_status"] = { current = function() return {} end },
		["diagnostics.adapters.setup_check_ports"] = { step_deadline_ms = function() return 1000 end },
		["diagnostics.adapters.bus_query"] = { new = function() return {} end },
		["core.events.loop"] = {},
	}, { "diagnostics.adapters.tray_check_ports" }, function()
		expect = require("diagnostics.adapters.tray_check_ports").new("tray").expect()
	end)
	return expect
end

local OTHERS = { type = "command", i18n = "others" }

helpers.describe("tray check ports declaration edges", function()
	helpers.it("draws nothing for an entry that is not a row", function()
		local expect = expect_over({ layout_emulation_others_commands = { 7, "text", OTHERS }, debug_menu = {} })
		helpers.assert_eq(expect.emulation_commands, { "others" })
	end)

	helpers.it("opens the logs switches at the logs header, not at an earlier one", function()
		local expect = expect_over({ layout_emulation_others_commands = { OTHERS }, debug_menu = {
			{ type = "section_header", i18n = "menu.debug.header_other" },
			{ type = "check", i18n = "other.switch" },
			{ type = "separator" },
			{ type = "check", i18n = LOGS },
			{ type = "section_header", i18n = LOGS },
			{ type = "check", i18n = "logs.switch" },
		} })
		helpers.assert_eq(expect.logs_switches, { "logs.switch" })
	end)
end)
