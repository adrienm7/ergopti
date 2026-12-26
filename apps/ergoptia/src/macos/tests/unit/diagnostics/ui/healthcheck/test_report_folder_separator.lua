--- tests/unit/diagnostics/ui/healthcheck/test_report_folder_separator.lua

--- ==============================================================================
--- MODULE: Diagnostics Report Folder Path (macOS)
--- DESCRIPTION:
--- The logger hands its folder with a trailing slash: the report folder the
--- support window shows and opens holds one separator there, not two.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "diagnostics.ui.healthcheck.helpers", "core.logger.engine.logger", "settings.engine.paths",
	"diagnostics.engine.reports.crash_reporter" }

helpers.describe("diagnostics paths: the report folder", function()
	for name, folder in pairs({ ["with its trailing slash"] = "/logs/app/", ["without one"] = "/logs/app" }) do
		helpers.it("joins the logger's folder " .. name, function()
			helpers.with_stub_scope(MODULES, function()
				local logger = helpers.make_logger_stub()
				logger.logs_dir = function() return folder end
				logger.today_log_path = function() return "/logs/app/today.log" end
				logger.today_errors_path = function() return "/logs/app/errors.log" end
				package.loaded[MODULES[2]] = logger
				package.loaded[MODULES[3]] = { is_initialized = function() return false end }
				package.loaded[MODULES[4]] = { reports_dir = function() return "/logs/app/crash/" end }
				package.loaded[MODULES[1]] = nil
				helpers.assert_eq(require(MODULES[1]).collect_paths("diagnostics").diagnostics_dir,
					"/logs/app/diagnostics")
			end)
		end)
	end
end)
