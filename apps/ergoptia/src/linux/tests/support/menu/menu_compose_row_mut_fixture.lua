--- tests/support/menu/menu_compose_row_mut_fixture.lua

--- ==============================================================================
--- MODULE: Compose Input Method Row Paths And States (Linux) Fixtures
--- DESCRIPTION:
--- Doubles shared by the menu compose row mutation tests.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.menu.menu_mut_doubles")

local STATE = require("core.text._generated.identifiers").linux_desktop.compose_state_file

--- Runs the body with the row module bound to a recording logger.
--- @param body function (Row, lines)
local function with_row(body)
	local logger, lines = doubles.logger()
	doubles.with_modules({
		["core.logger.engine.shim"] = logger,
		["settings.engine.paths"] = { config_home = function() return "/home/u/.config" end },
	}, function() body(helpers.fresh_module("menu.ui.compose_input_method_row"), lines) end)
end

--- A getenv double.
--- @param values table
--- @return function
local function env(values)
	return function(name) return values[name] end
end

--- A context reading one state text.
local function context(text, values, read_paths)
	return {
		t = function(key) return "t:" .. key end,
		getenv = env(values or {}),
		read_file = function(path)
			if read_paths then read_paths[#read_paths + 1] = path end
			return text
		end,
	}
end

local M = {}
M.STATE = STATE
M.with_row = with_row
M.env = env
M.context = context

return M
