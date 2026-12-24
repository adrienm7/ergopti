--- tests/support/layouts/registry_engine_scope.lua

--- ==============================================================================
--- MODULE: Registry Engine Scope
--- DESCRIPTION:
--- Loads one module of layouts/engine/ afresh with a logger that keeps what it
--- was told, and with the collaborators a case replaces, then restores every
--- cache entry and the hs global. Shared by the registry engine's tests, so each
--- one states only its case.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local LOGGER_MODULES = { "core.logger.engine.logger", "core.logger.engine.shim" }

--- A logger stub that records every line by level.
--- @return table logger The stub, as the real module's surface.
--- @return table lines { { level, tag, message, ... } } in order.
function M.recording_logger()
	local logger, lines = helpers.make_logger_stub(), {}
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(tag, message, ...) lines[#lines + 1] = { level, tag, message, ... } end
	end
	return logger, lines
end

--- How many lines were logged at one level.
--- @param lines table M.recording_logger's lines.
--- @param level string
--- @return integer
function M.count(lines, level)
	local count = 0
	for _, line in ipairs(lines) do
		if line[1] == level then count = count + 1 end
	end
	return count
end

--- Asserts that a call is refused with a reason, blamed on the line that made it.
--- @param call function The refused call, made in the caller's own file.
--- @param reason string A part of the reason.
function M.refuses_caller(call, reason)
	local ok, err = pcall(call)
	helpers.assert_eq(ok, false, "refused: " .. reason)
	local file = debug.getinfo(call, "S").short_src:match("[^/]+$")
	helpers.assert_contains(tostring(err), file, "the error points at the caller")
	helpers.assert_contains(tostring(err), reason)
end

--- Runs a case over a fresh module, then restores everything it replaced.
--- @param module_name string The module under test.
--- @param replaced table { [module name] = its stand-in }
--- @param body function body(module, lines)
--- @param hs_stub table|nil The hs global of the case; the current one by default.
function M.run(module_name, replaced, body, hs_stub)
	local names = { module_name, LOGGER_MODULES[1], LOGGER_MODULES[2] }
	for name in pairs(replaced) do names[#names + 1] = name end
	helpers.with_stub_scope(names, function()
		local logger, lines = M.recording_logger()
		for _, name in ipairs(LOGGER_MODULES) do package.loaded[name] = logger end
		for name, stand_in in pairs(replaced) do package.loaded[name] = stand_in end
		if hs_stub ~= nil then _G.hs = hs_stub end
		body(require(module_name), lines)
	end)
end

return M
