--- tests/support/core/lifecycle/recorded_module.lua

--- ==============================================================================
--- MODULE: Recorded Module Fixture
--- DESCRIPTION:
--- Loads one module over a logger that keeps its error lines, so that a test can
--- assert which refusals were logged, and in which order.
---
--- FEATURES & RATIONALE:
--- 1. Each line carries the module name the code logged under: a line filed under
---    another owner is as lost as a missing one.
--- 2. The package cache is restored by the harness, also when a case fails.
--- ==============================================================================

local helpers = require("tests.helpers")

local LOGGER = "core.logger.engine.logger"

local M = {}

--- Runs a case over a fresh module and its recorded error lines.
--- @param name string Dotted module name.
--- @param callback function Receives (module, log).
function M.run(name, callback)
	helpers.with_fresh_modules({ name, LOGGER }, function()
		local log = {}
		local logger = helpers.make_logger_stub()
		logger.error = function(module, message, ...)
			log[#log + 1] = module .. ": " .. string.format(message, ...)
		end
		package.loaded[LOGGER] = logger
		callback(require(name), log)
	end)
end

--- Asserts the whole log by one fragment per line, each under the module's name.
--- @param name string Dotted module name.
--- @param log table Recorded lines.
--- @param ... string Expected fragments, in order.
function M.assert_log(name, log, ...)
	local expected = { ... }
	helpers.assert_eq(#log, #expected, table.concat(log, "\n"))
	for index, fragment in ipairs(expected) do
		helpers.assert_contains(log[index], name .. ": ")
		helpers.assert_contains(log[index], fragment)
	end
end

return M
