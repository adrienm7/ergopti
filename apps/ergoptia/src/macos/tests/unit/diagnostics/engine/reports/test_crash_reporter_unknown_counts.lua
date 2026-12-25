--- tests/unit/diagnostics/engine/reports/test_crash_reporter_unknown_counts.lua

--- ==============================================================================
--- MODULE: Crash Report Counts Nobody Collected (macOS)
--- DESCRIPTION:
--- A report whose diagnostics were not collected or failed says the session's
--- warnings and errors are unknown: « 0 warnings, 0 errors » is a claim.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "diagnostics.engine.reports.crash_reporter"
local MODULES = { MODULE, "core.logger.engine.logger", "diagnostics.ui.healthcheck", "updater.engine",
	"diagnostics.engine.reports.snapshot", "settings.engine.paths" }

--- The counts of one report over the healthcheck `run`.
local function counts(run, context)
	local found
	local previous = rawget(_G, "hs")
	helpers.with_stub_scope(MODULES, function()
		local logger = helpers.make_logger_stub()
		logger.ring_buffer_snapshot = function() return {} end
		package.loaded[MODULES[2]] = logger
		package.loaded[MODULES[3]] = { run = run }
		package.loaded[MODULES[4]] = { current_version = function() return "1" end }
		package.loaded[MODULES[5]] = { resolve_commit = function() return "c", "git" end }
		package.loaded[MODULES[6]] = { is_initialized = function() return false end }
		_G.hs = { configdir = "/c" }
		package.loaded[MODULE] = nil
		local record = require(MODULE).report("boom", context)
		found = { record.session_warnings, record.session_errors }
	end)
	_G.hs = previous
	return found
end

helpers.describe("crash report: counts that were not collected", function()
	local cases = {
		["no probe was asked"] = { function() error("never called") end, nil },
		["the diagnostics raised"] = { function() error("broken", 0) end, { system_probes = true } },
		["the snapshot holds no sections"] = { function() return {} end, { system_probes = true } },
		["the issues hold no count"] = { function() return { sections = {} } end, { system_probes = true } },
	}
	for name, case in pairs(cases) do
		helpers.it("says unknown when " .. name, function()
			helpers.assert_eq(counts(case[1], case[2]), { "unknown", "unknown" })
		end)
	end

	helpers.it("keeps the counts it read, a true zero included", function()
		helpers.assert_eq(counts(function()
			return { sections = { issues = { warn_count = 0, err_count = 2 } } }
		end, { system_probes = true }), { "0", "2" })
	end)
end)
