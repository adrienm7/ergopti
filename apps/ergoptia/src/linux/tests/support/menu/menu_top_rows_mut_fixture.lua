--- tests/support/menu/menu_top_rows_mut_fixture.lua

--- ==============================================================================
--- MODULE: Menu Top Level Rows (Linux) Fixtures
--- DESCRIPTION:
--- Doubles shared by the menu top rows mutation tests.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")

local ABSENT = doubles.ABSENT

--- A manifest renderer double that records every row request.
--- @return table manifest, table calls
local function manifest_double()
	local calls = {}
	local manifest = {}
	manifest.command_row = function(menu, id, commands, getters)
		calls[#calls + 1] = { kind = "command", menu = menu, id = id, commands = commands, getters = getters }
		return { id = id }
	end
	manifest.check_row = function(menu, id, commands, getters)
		calls[#calls + 1] = { kind = "check", menu = menu, id = id, commands = commands, getters = getters }
		return { id = id }
	end
	return manifest, calls
end

--- Loads one row part over the doubles and runs the body with it.
--- @param name string Part module.
--- @param modules table Doubles installed for the load and the body.
--- @param body function (part, lines)
local function with_part(name, modules, body)
	local logger, lines = doubles.logger()
	modules["core.logger.engine.shim"] = logger
	doubles.with_modules(modules, function()
		body(helpers.fresh_module(name), lines)
	end)
end

--- Loads one row part while the manifest renderer cannot be required.
--- @param name string
--- @param broken any False to fail the require, or a non-table module.
--- @param body function (part, lines)
local function without_manifest(name, broken, body)
	local preload = package.preload["menu.engine.manifest_menu"]
	package.preload["menu.engine.manifest_menu"] = function()
		if broken == false then error("no manifest renderer") end
		return broken
	end
	local ok, err = pcall(with_part, name, { ["menu.engine.manifest_menu"] = ABSENT }, body)
	package.preload["menu.engine.manifest_menu"] = preload
	if not ok then error(err, 0) end
end

local WINDOW_ROWS = {
	{
		part = "menu.ui.typing_trainer", id = "typing_trainer",
		target = "layouts.ui.ergotype", method = "open",
		log = { "error|menu.ui.typing_trainer|No webview manager in the menu context — ", "the typing trainer cannot open." },
		gone = { "error|menu.ui.typing_trainer|The menu manifest is unavailable — the ", "typing trainer row is not drawn." },
	},
	{
		part = "menu.ui.ergopti_studio", id = "ergopti_studio",
		target = "layouts.ui.layout_manager.bridge", method = "open_editor_window",
		-- The row's former product name sits between these: it is not spelled here.
		log = { "error|menu.ui.ergopti_studio|No webview manager in the menu context — ", " cannot open." },
		gone = { "error|menu.ui.ergopti_studio|The menu manifest is unavailable — the ", " row is not drawn." },
	},
}

--- Builds the Quit row over a confirmation double and clicks it.
--- @param on_quit function|nil
--- @param script table { answer, ask_first }
--- @return table seen
local function click_quit(on_quit, script)
	local manifest, calls = manifest_double()
	local seen = { refused = {}, runs = 0, asked = {} }
	with_part("menu.ui.builder.quit", {
		["menu.engine.manifest_menu"] = manifest,
		["menu.ui.builder.dialogs"] = {
			ask_yes_no = function(...) seen.asked = { n = select("#", ...), ... }; return "asked" end,
			plain_markup = function(text) return "<" .. text .. ">" end,
		},
		["core.lifecycle.engine.shutdown.quit_confirmation"] = { run = function(ports)
			seen.runs = seen.runs + 1
			seen.ports = ports
			return script.answer
		end },
		["menu.ui.builder.feature_notice"] = { quit_refused = function(get) seen.refused[#seen.refused + 1] = get end },
	}, function(part, lines)
		doubles.with_fields(_G, { i18n_safe = function(key) return key end }, function()
			local row = part.build({ on_quit = on_quit })
			helpers.assert_eq(row.id, "quit")
			helpers.assert_eq(calls[1].menu, "top_level")
			helpers.assert_eq(calls[1].id, "quit")
			calls[1].commands.quit()
			seen.i18n_safe = i18n_safe
			if seen.ports then
				seen.reply = seen.ports.ask("Title", "Text", "Quit", "Cancel")
			end
		end)
		seen.lines = lines
	end)
	return seen
end

--- Builds the Reload row, clicks it and reports what happened.
--- @param ctx table Menu context.
--- @param notify function|nil The refusal notice double.
--- @return table lines, number notices, table row
local function click_reload(ctx, notify)
	local manifest, calls = manifest_double()
	local notices, out_lines, out_row = 0, nil, nil
	with_part("menu.ui.builder.reload", {
		["menu.engine.manifest_menu"] = manifest,
		["settings.ui.reload_refusal"] = { notify = function()
			notices = notices + 1
			if notify then return notify() end
			return true
		end },
	}, function(part, lines)
		out_row = part.build(ctx)
		helpers.assert_eq(calls[1].menu, "top_level")
		helpers.assert_eq(calls[1].id, "reload")
		calls[1].commands.reload()
		out_lines = lines
	end)
	return out_lines, notices, out_row
end

local REQUESTED = "info|menu.ui.builder.reload|Reload requested from the tray menu…"

--- The auto clicker double: records each switch read and write.
--- @return table double, table calls
local function auto_click_double()
	local calls = {}
	return {
		toggle_switch = function(name) calls[#calls + 1] = "toggle:" .. name; return "toggled " .. name end,
		switch_on = function(name) calls[#calls + 1] = "on:" .. name; return name == "keep_awake" end,
		auto_click_available = function() return "available" end,
		preset_rows = function() return "presets" end,
		status_rows = function() return "statuses" end,
	}, calls
end

--- Asserts a logged line by its two ends.
local function assert_line(line, ends)
	helpers.assert_eq(line:sub(1, #ends[1]), ends[1])
	helpers.assert_eq(line:sub(-#ends[2]), ends[2])
end

local M = {}
M.assert_line = assert_line
M.manifest_double = manifest_double
M.with_part = with_part
M.without_manifest = without_manifest
M.WINDOW_ROWS = WINDOW_ROWS
M.click_quit = click_quit
M.click_reload = click_reload
M.REQUESTED = REQUESTED
M.auto_click_double = auto_click_double

return M
