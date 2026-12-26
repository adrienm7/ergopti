--- tests/unit/diagnostics/engine/test_reports_survivors.lua

--- ==============================================================================
--- MODULE: Crash Reporter And Snapshot Degraded Collaborators
--- DESCRIPTION:
--- A file system adapter that is not a table, a log buffer or configuration
--- folder that is not there, and the folder the commit lookup starts from.
--- ==============================================================================

local helpers = require("tests.helpers")

local REPORTER = "diagnostics.engine.reports.crash_reporter"
local ADAPTER = "core.fs.adapters.file_system"
local SNAPSHOT = "diagnostics.engine.reports.snapshot"
local MODULES = {
	REPORTER, ADAPTER, SNAPSHOT, "core.logger.engine.logger", "updater.engine",
	"settings.engine.paths", "core.fs.engine.dir",
}

--- Loads the reporter over scripted collaborators and restores _G.hs.
local function with_reporter(options, body)
	local previous_hs = rawget(_G, "hs")
	local ok, err = pcall(helpers.with_stub_scope, MODULES, function()
		local lines, logger = {}, helpers.make_logger_stub()
		for _, level in ipairs({ "error", "warn" }) do
			logger[level] = function(_, format, ...) lines[#lines + 1] = level .. " " .. string.format(format, ...) end
		end
		logger.ring_buffer_snapshot = options.ring or function() return { "tail" } end
		logger.redact_message = function(text) return text end
		logger.crash_reports_dir = function() return "/c/" end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["updater.engine"] = { current_version = function() return "1" end }
		package.loaded[SNAPSHOT] = { resolve_commit = function() return "h", "git" end }
		package.loaded["settings.engine.paths"] = { is_initialized = function() return false end }
		local old = {}
		for day = 1, 28 do
			for hour = 0, 1 do old[#old + 1] = string.format("2026-01-%02dT0%d-00-00Z.json", day, hour) end
		end
		package.loaded["core.fs.engine.dir"] = { try_entries = function() return old, true end }
		package.loaded[ADAPTER] = options.adapter
		_G.hs = options.hs or { configdir = "/h", fs = { attributes = function() return true end } }
		package.loaded[REPORTER] = nil
		body(require(REPORTER), lines)
	end)
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

local REPORT = { timestamp = "2026-05-05T00:00:00Z", error_msg = "e" }

helpers.describe("crash reporter: a file system adapter that is not a table", function()
	helpers.it("saves nothing and says persistence is unavailable", function()
		with_reporter({ adapter = true }, function(Reporter)
			helpers.assert_nil(Reporter.save(REPORT))
		end)
	end)

	helpers.it("skips retention when the adapter is gone after the write", function()
		with_reporter({ adapter = { create_if_absent = function()
			package.loaded[ADAPTER] = true
			return true, "created"
		end } }, function(Reporter, lines)
			Reporter.save(REPORT)
			helpers.assert_eq(lines, {
				"error Crash report retention cannot delete: the file system adapter is unavailable." })
		end)
	end)
end)

helpers.describe("crash reporter: what is not there", function()
	helpers.it("carries no log tail when the buffer answers nothing", function()
		with_reporter({ ring = function() return nil end }, function(Reporter)
			local record = Reporter.report("e")
			helpers.assert_true(record.log_tail == "" or record.log_tail == "unknown", tostring(record.log_tail))
		end)
	end)

	helpers.it("names no script folder when the host has no configuration path", function()
		local without
		with_reporter({ hs = { configdir = "" } }, function(Reporter) without = Reporter.report("e").script_dir end)
		with_reporter({ hs = { configdir = 5 } }, function(Reporter)
			helpers.assert_eq(Reporter.report("e").script_dir, without)
		end)
	end)
end)

helpers.describe("snapshot: where the commit lookup starts", function()
	helpers.it("starts from the folder of the collector itself", function()
		helpers.with_stub_scope({ "core.logger.engine.logger", SNAPSHOT }, function()
			local warnings, logger = {}, helpers.make_logger_stub()
			logger.warn = function(_, format, ...) warnings[#warnings + 1] = string.format(format, ...) end
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded[SNAPSHOT] = nil
			local Snapshot = require(SNAPSHOT)
			Snapshot.resolve_commit({ shared_root = "/shared",
				fs = { read = function() return nil end, exists = function() return false end } })
			local file = debug.getinfo(Snapshot.resolve_commit, "S").source:sub(2)
			local folder = file:match("^(.*)/[^/]*$")
			helpers.assert_contains(warnings[1], "'" .. folder .. "' is not inside a git checkout")
		end)
	end)
end)
