--- tests/unit/diagnostics/engine/reports/test_crash_reporter_no_window_title.lua

--- ==============================================================================
--- MODULE: A Crash Report Holds No Window Title (macOS)
--- DESCRIPTION:
--- A title names a document or a person: the report on disk holds neither the
--- focused window's title nor one a caller puts in its context (maintainer
--- decision).
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "diagnostics.engine.reports.crash_reporter"
local MODULES = { MODULE, "core.logger.engine.logger", "updater.engine", "diagnostics.engine.reports.snapshot",
	"settings.engine.paths", "core.fs.engine.dir", "core.fs.adapters.file_system" }
local TITLE = "Invoice for quimby"

helpers.describe("crash report: no window title (macOS)", function()
	helpers.it("writes none, though a window has one and the caller names one", function()
		local written
		local previous = rawget(_G, "hs")
		local ok, err = pcall(helpers.with_stub_scope, MODULES, function()
			local logger = helpers.make_logger_stub()
			logger.ring_buffer_snapshot = function() return {} end
			logger.redact_message = function(text) return text end
			logger.crash_reports_dir = function() return "/logs/crash/" end
			package.loaded[MODULES[2]] = logger
			package.loaded[MODULES[3]] = { current_version = function() return "1" end }
			package.loaded[MODULES[4]] = { resolve_commit = function() return "c", "git" end }
			package.loaded[MODULES[5]] = { is_initialized = function() return false end }
			package.loaded[MODULES[6]] = { try_entries = function() return {}, true end }
			package.loaded[MODULES[7]] = { create_if_absent = function(_, content)
				written = content
				return true, "created"
			end }
			local window = { title = function() return TITLE end }
			_G.hs = { configdir = "/c", window = { focusedWindow = function() return window end },
				fs = { attributes = function() return true end, mkdir = function() return true end } }
			package.loaded[MODULE] = nil
			local reporter = require(MODULE)
			reporter.save(reporter.report("boom", { active_title = TITLE, window_title = TITLE, active_app = TITLE }))
		end)
		_G.hs = previous
		if not ok then error(err, 0) end
		helpers.assert_contains(written, "boom")
		helpers.assert_eq(written:find("quimby", 1, true), nil, written)
	end)
end)
