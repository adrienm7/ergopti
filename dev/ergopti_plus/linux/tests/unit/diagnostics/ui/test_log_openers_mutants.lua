--- tests/unit/diagnostics/ui/test_log_openers_mutants.lua

--- ==============================================================================
--- MODULE: Log Openers Caller Errors (Linux)
--- DESCRIPTION:
--- A refused argument points at the line that passed it, and lines are logged
--- under the openers' tag.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")
local Tagged = require("tests.support.diagnostics.tagged_logger")

local function with_openers(body)
	local logger, lines = Tagged.new()
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["core.logger.engine.sink"] = { errors_log_path = function() return "/l/errors.log" end },
		["core.fs.engine.regular_file_reader"] = { ENOENT = 2, open = function() return nil, "gone", 2 end },
	}, { "diagnostics.ui.log_openers" }, function()
		body(require("diagnostics.ui.log_openers"), lines)
	end)
end

helpers.describe("log openers caller errors", function()
	helpers.it("blames the caller's line for a missing opener", function()
		with_openers(function(Openers)
			local line
			local ok, err = pcall(function()
				line = debug.getinfo(1, "l").currentline + 1
				Openers.open_logs_folder("x")
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "test_log_openers_mutants.lua:" .. line .. ": log openers need an opener function")
		end)
	end)

	helpers.it("logs under the openers' tag", function()
		with_openers(function(Openers, lines)
			Openers.open_today_errors(function() end, function() return true end)
			helpers.assert_eq(lines, { "info|log_openers|No errors file for today at '/l/errors.log'; the user is told instead." })
		end)
	end)
end)
