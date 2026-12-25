--- tests/unit/diagnostics/engine/reports/test_crash_reporter_unknown_counts.lua

--- ==============================================================================
--- MODULE: Crash Report Counts Nobody Could Read (Linux)
--- DESCRIPTION:
--- A logger that cannot give the session's counts leaves them unknown in the
--- report: « 0 warnings, 0 errors » is a claim.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local MODULE = "diagnostics.engine.reports.crash_reporter"
local Json = require("core.text.engine.json")

--- The counts written into one report over a logger answering `issues`.
local function counts(issues)
	local logger = Doubles.logger()
	logger.session_issues = issues
	logger.ring_buffer_snapshot = function() return {} end
	local parts = {}
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["core.process.engine.system_commands"] = { path = function(name) return "/bin/" .. name end },
		["core.logger.engine.sink"] = {
			capture_redactor = function()
				return function(text) return text end, function() return true end
			end,
			crash_reports_dir = function() return "/logs/crash_reports" end,
		},
		["core.fs.engine.regular_file_writer"] = { open = function()
			local file = { write = function(_, text) parts[#parts + 1] = text; return true end,
				close = function() return true end }
			return file, nil, nil, nil, function() return true end
		end },
		["core.fs.engine.native_directory"] = { entries = function() return {} end },
		["core.i18n.engine.i18n"] = { get = function(key) return key end },
		["platform.system.notifier"] = { send = function() end },
	}, { MODULE }, function()
		local execute = os.execute
		os.execute = function() return true end
		local ok, err = pcall(require(MODULE).dump, "engine", "boom")
		os.execute = execute
		if not ok then error(err, 0) end
	end)
	local record = Json.decode(parts[1])
	return { record.session_warnings, record.session_errors }
end

helpers.describe("crash report: counts the logger cannot give (linux)", function()
	local answers = { ["raises"] = function() error("no counts", 0) end, ["answers no table"] = function() return 4 end,
		["holds no count"] = function() return {} end }
	for name, answer in pairs(answers) do
		helpers.it("says unknown when the logger " .. name, function()
			helpers.assert_eq(counts(answer), { "unknown", "unknown" })
		end)
	end

	helpers.it("keeps the counts it read, a true zero included", function()
		helpers.assert_eq(counts(function() return { warn_count = 0, err_count = 2 } end), { "0", "2" })
	end)
end)
