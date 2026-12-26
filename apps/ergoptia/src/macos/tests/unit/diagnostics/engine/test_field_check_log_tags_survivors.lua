--- tests/unit/diagnostics/engine/test_field_check_log_tags_survivors.lua

--- ==============================================================================
--- MODULE: Field Check Log Tags And Reset
--- DESCRIPTION:
--- The tag under which the field check runner and the layout rows check log, and
--- the test reset that releases a run that never finished.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = {
	"core.logger.engine.logger", "diagnostics.engine.field_check.field_check",
	"diagnostics.engine.field_check.checks", "diagnostics.engine.field_check.layout_rows",
}

--- Runs a body with a logger that records "level tag" for every line.
local function with_logger(body)
	helpers.with_stub_scope(MODULES, function()
		local lines, logger = {}, helpers.make_logger_stub()
		for _, level in ipairs({ "start", "success", "warn", "error", "evidence" }) do
			logger[level] = function(tag) lines[#lines + 1] = level .. " " .. tostring(tag) end
		end
		package.loaded["core.logger.engine.logger"] = logger
		for index = 2, #MODULES do package.loaded[MODULES[index]] = nil end
		body(lines)
	end)
end

helpers.describe("field check runner: tag and reset", function()
	helpers.it("logs a run under field_check and releases it on reset", function()
		with_logger(function(lines)
			package.loaded["diagnostics.engine.field_check.checks"] = { checks = { never = function() end } }
			local Engine = require("diagnostics.engine.field_check.field_check")
			helpers.assert_true(Engine.run("never", {}, function() end))
			helpers.assert_true(Engine.is_running())
			helpers.assert_eq(lines, { "start field_check" })
			Engine._reset()
			helpers.assert_eq(Engine.is_running(), false)
		end)
	end)
end)

helpers.describe("layout rows check: tag", function()
	helpers.it("names itself when it has no environment", function()
		with_logger(function(lines)
			local Check = require("diagnostics.engine.field_check.layout_rows")
			local report = require("diagnostics.engine.field_check.report").new_report("layout_rows")
			Check.layout_rows({ layout_rows_env = function() return nil, "boom" end }, report, function() end)
			helpers.assert_eq(lines, { "error field_check.layout_rows" })
		end)
	end)
end)
