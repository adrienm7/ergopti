--- tests/support/keyboard/runtime_ports_harness.lua

--- ==============================================================================
--- MODULE: Owned Runtime Ports Harness
--- DESCRIPTION:
--- The fakes the owned runtime adapters are tested with: a logger that keeps
--- every line with its variant and tag, a command runner that records each
--- argument vector with its deadline, and a progress reporter that records what
--- the user is shown.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local LOGGER = "core.logger.engine.logger"
local KE_PATHS = "keyboard.adapters.karabiner.ke_paths"
local LEVELS = { "debug", "trace", "done", "info", "start", "success", "evidence", "warn", "error" }

--- Runs a body over a freshly loaded module whose log lines are recorded.
--- @param module_name string Module under test.
--- @param body function fn(module, lines): each line reads "variant tag: message".
--- @param also table|nil Other modules the body stubs or reloads.
function M.with_module(module_name, body, also)
	local owned = { LOGGER, KE_PATHS, module_name }
	for _, name in ipairs(also or {}) do owned[#owned + 1] = name end
	helpers.with_stub_scope(owned, function()
		local lines, logger = {}, helpers.make_logger_stub()
		for _, level in ipairs(LEVELS) do
			logger[level] = function(tag, message, ...)
				lines[#lines + 1] = level .. " " .. tostring(tag) .. ": " .. string.format(message, ...)
			end
		end
		package.loaded[LOGGER] = logger
		body(require(module_name), lines)
	end)
end

--- A command runner over canned answers.
--- @param answer function fn(executable, args) -> code, stdout, stderr; a first value of "hold" keeps the callback.
--- @return function exec The port.
--- @return table commands Recorded { executable, args, timeout, environment, callback }.
function M.runner(answer)
	local commands = {}
	return function(executable, args, timeout, callback, environment)
		commands[#commands + 1] = { executable = executable, args = args, timeout = timeout,
			environment = environment, callback = callback }
		local code, stdout, stderr = answer(executable, args)
		if code == "hold" then return end
		callback(code, stdout, stderr)
	end, commands
end

--- The executable, arguments and deadline of each recorded command.
--- @param commands table runner's record.
--- @return table vectors
function M.vectors(commands)
	local vectors = {}
	for index, command in ipairs(commands) do
		vectors[index] = { command.executable, command.args, command.timeout }
	end
	return vectors
end

--- A progress reporter that records every call with its values.
--- @param without_notes boolean|nil Offer no `note`, which a reporter may lack.
--- @return table reporter
--- @return table events Recorded { name, ... }.
function M.reporter(without_notes)
	local events, reporter = {}, {}
	for _, name in ipairs({ "step", "done", "failed", "cancelled", "released", "note" }) do
		reporter[name] = function(...) events[#events + 1] = { name, ... } end
	end
	if without_notes then reporter.note = nil end
	return reporter, events
end

--- Asserts that a call is refused with an error that names its cause.
--- @param expected string Text the error must hold.
--- @param fn function Refused call.
function M.assert_raises(expected, fn, ...)
	local called, failure = pcall(fn, ...)
	helpers.assert_eq(called, false, "refused: " .. expected)
	helpers.assert_true(tostring(failure):find(expected, 1, true) ~= nil, "the error reads: " .. tostring(failure))
end

return M
