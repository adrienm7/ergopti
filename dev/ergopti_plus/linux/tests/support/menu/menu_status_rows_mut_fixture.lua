--- tests/support/menu/menu_status_rows_mut_fixture.lua

--- ==============================================================================
--- MODULE: Problem Rows, Shortcut Hints, Notices And Timed Build (Linux) Fixtures
--- DESCRIPTION:
--- Doubles shared by the menu status rows mutation tests.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")

-- The declared command of each problem code, written from menu.toml.
local CODES = {
	windows_lgi = "component_problem_windows_lgi",
	windows_webkit = "component_problem_windows_webkit",
	layout_unresolved = "component_problem_layout_unresolved",
	kwin_focus_script = "component_problem_kwin_focus_script",
	gnome_focus_extension = "component_problem_gnome_focus_extension",
	text_automation_atspi_unavailable = "component_problem_text_automation_atspi_unavailable",
	text_automation_no_accessible_window = "component_problem_text_automation_no_accessible_window",
	text_automation_no_focus_answer = "component_problem_text_automation_no_focus_answer",
	text_automation_context_unavailable = "component_problem_text_automation_context_unavailable",
	text_automation_no_detector = "component_problem_text_automation_no_detector",
	text_automation_window_policy_failed = "component_problem_text_automation_window_policy_failed",
	ergopti_layout_install_failed = "component_problem_ergopti_layout_install_failed",
	ergopti_layout_activate_failed = "component_problem_ergopti_layout_activate_failed",
	ergopti_layout_uninstall_failed = "component_problem_ergopti_layout_uninstall_failed",
	screen_vision_capture = "component_problem_screen_vision_capture",
	screen_vision_ocr = "component_problem_screen_vision_ocr",
}

--- The LLM entry declaring the health dot, among rows that must not be read.
local TOP_LEVEL = {
	"not a row",
	{ id = "hotstrings", health_dot = { unreachable = "H" } },
	{ id = "llm", health_dot = "not a table" },
	{ id = "llm", health_dot = { unreachable = "R" } },
}

--- Builds the problem rows over doubles.
--- @param problems table
--- @param world table { top, show_result, refuse, boundary, no_boundary }
--- @return table rows, table seen, table lines
local function build_rows(problems, world)
	local logger, lines = doubles.logger()
	local seen = { commands = {}, shown = {}, templates = {} }
	local manifest = {
		get_array = function(key) seen.array = key; return world.top end,
		command_row = function(menu, id, commands, getters)
			seen.commands[#seen.commands + 1] = { menu = menu, id = id, commands = commands, getters = getters }
			if world.refuse then return nil end
			local dot = getters.linux_component_health_dot()
			return { id = id, label = dot .. " Label of " .. id }
		end,
		template_rows = function(menu) seen.templates[#seen.templates + 1] = menu; return world.boundary end,
	}
	local rows
	doubles.with_modules({
		["core.logger.engine.shim"] = logger,
		["menu.engine.manifest_menu"] = manifest,
	}, function()
		local Rows = helpers.fresh_module("menu.ui.builder.component_status_rows")
		rows = Rows.build({
			status = { current = function() return problems end },
			show = function(title, body) seen.shown[#seen.shown + 1] = title .. "|" .. body; return world.show_result end,
		})
	end)
	return rows, seen, lines
end

local ROWS = "menu.ui.builder.component_status_rows"

--- Runs the body with the hint module over a chord slot double.
--- @param slot function hint_slot.
--- @param body function (Hint, lines)
local function with_hint(slot, body)
	local logger, lines = doubles.logger()
	doubles.with_modules({
		["core.logger.engine.shim"] = logger,
		["shortcuts.engine.script_chords"] = { hint_slot = slot },
		["menu.engine.manifest_menu"] = { get_array = function(key)
			assert(key == "top_level", "only the root is read")
			return {
				{ id = "suspend", i18n = "k.suspend" }, { id = "reload", i18n = "k.reload", platforms = { "linux" } },
				{ id = "quit", i18n = "k.quit", platforms = { "hs" } },
			}
		end },
	}, function() body(helpers.fresh_module("menu.ui.builder.shortcut_hint"), lines) end)
end

--- A lookup holding one template.
local function lookup(template)
	return function(key)
		if key == "menu.global.shortcut_hint" then return template end
		return "<" .. key .. ">"
	end
end

local function with_notice(send, body)
	local logger, lines = doubles.logger()
	local sent = {}
	doubles.with_modules({
		["core.logger.engine.shim"] = logger,
		["platform.system.notifier"] = { send = function(text, opts)
			sent[#sent + 1] = { text, opts }
			return send
		end },
	}, function() body(helpers.fresh_module("menu.ui.builder.feature_notice"), sent, lines) end)
end

local TAG = "|menu.ui.builder.feature_notice|"

--- Runs one timed build over doubles.
--- @param built any What the builder answers.
--- @param body function (Timed, world, lines)
local function with_timed(body)
	local logger, lines = doubles.logger()
	local world = { stops = {}, judged = {} }
	doubles.with_modules({
		["core.logger.engine.shim"] = logger,
		["metrics.engine.perf.phase_stats"] = {
			now = function() return "t0" end,
			stop = function(phase, started) world.stops[#world.stops + 1] = { phase, started }; return 12.34 end,
		},
		["menu.ui.builder.shortcut_hint"] = { decorate = function(rows, t)
			world.decorated, world.lookup = rows, t
			return rows
		end },
		["core.i18n.engine.i18n"] = { get = function() return "g" end },
		["core.logger.engine.perf_budget"] = { judge = function(...)
			world.judged = { n = select("#", ...), ... }
		end },
		["core.timing.engine.timings"] = { ms = function(section, name) return section .. "." .. name end },
	}, function()
		world.logger = logger
		body(helpers.fresh_module("menu.ui.builder.timed_build"), world, lines)
	end)
end

local M = {}
M.CODES = CODES
M.TOP_LEVEL = TOP_LEVEL
M.build_rows = build_rows
M.ROWS = ROWS
M.with_hint = with_hint
M.lookup = lookup
M.with_notice = with_notice
M.TAG = TAG
M.with_timed = with_timed

return M
