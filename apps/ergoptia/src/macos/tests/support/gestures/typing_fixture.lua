--- tests/support/gestures/typing_fixture.lua

--- ==============================================================================
--- MODULE: Gesture Typing World
--- DESCRIPTION:
--- Extends the shared Actions fixture with what a reader of a refused action
--- needs: every log line with its level, and what each handler answered.
--- ==============================================================================

local helpers = require("tests.helpers")
local Actions = require("tests.support.gestures.actions_fixture")
local M = {}

local LEVELS = { "debug", "trace", "info", "start", "success", "done", "warn", "error" }
local OWNERS = {
	"platform.focus.window_manager",
	"core.ui.engine.native_app_switcher_owner",
	"clipboard.adapters.clipboard",
	"clipboard.borrowers",
	"gestures.engine.action_confirm",
	"gestures.engine.app_switch",
}

--- Records every line of the logger double with its level and module.
--- @param world table The scenario world.
local function record_logs(world)
	local logger = package.loaded["core.logger.engine.logger"]
	world.logger, world.log = logger, {}
	for _, level in ipairs(LEVELS) do
		logger[level] = function(module_name, message, ...)
			local ok, text = pcall(string.format, message, ...)
			world.log[#world.log + 1] = {
				level = level, module = module_name, text = ok and text or tostring(message),
			}
			if world.on_log then world.on_log(level, world.log[#world.log].text) end
		end
	end
	local callback = logger.callback
	logger.callback = function(...)
		local ran, answer = callback(...)
		world.answer = answer
		return ran, answer
	end
end

--- Adds the questions a scenario asks about logs and answers.
--- @param world table The scenario world.
local function add_queries(world)
	--- Counts the lines of one level holding a plain text.
	function world.logged(level, needle)
		local count = 0
		for _, line in ipairs(world.log) do
			if line.level == level and line.text:find(needle, 1, true) then count = count + 1 end
		end
		return count
	end
	--- Requires one exact number of lines, one unless said otherwise.
	function world.expect_log(level, needle, count)
		local found = world.logged(level, needle)
		if found == (count or 1) then return end
		local lines = {}
		for _, line in ipairs(world.log) do lines[#lines + 1] = line.level .. ": " .. line.text end
		error(("expected %d %s line(s) with '%s', found %d in:\n%s"):format(
			count or 1, level, needle, found, table.concat(lines, "\n")), 2)
	end
	--- Runs one action; answers whether it was dispatched and what it returned.
	function world.run(name, binding)
		world.answer = nil
		return world.actions.execute_single(name, binding), world.answer
	end
end

--- Builds one world over a freshly loaded Actions registry.
--- @param fresh function The Actions fixture constructor.
--- @param controls table|nil The Actions fixture controls, live during the test.
--- @return table world
local function build(fresh, controls)
	local world = { controls = controls or {} }
	world.actions, world.calls = fresh(world.controls)
	world.hs = world.calls.hs
	world.input = package.loaded["platform.input.synthetic_input"]
	world.aux = package.loaded["gestures.engine.actions_aux_owner"]
	world.urls = world.calls.opened_urls
	record_logs(world)
	add_queries(world)
	return world
end

--- Registers one scenario that owns its world for its whole execution.
--- @param name string Test case name.
--- @param controls table|function|nil Actions fixture controls, or the scenario.
--- @param scenario function|nil Receives the world.
function M.it(name, controls, scenario)
	if type(controls) == "function" then controls, scenario = nil, controls end
	helpers.it(name, function()
		helpers.with_stub_scope(OWNERS, function()
			Actions.with_fixture(function(fresh)
				local own = {}
				for key, value in pairs(controls or {}) do own[key] = value end
				scenario(build(fresh, own))
			end)
		end)
	end)
end

return M
