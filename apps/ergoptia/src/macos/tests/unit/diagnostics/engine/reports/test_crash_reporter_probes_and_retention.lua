--- tests/unit/diagnostics/engine/reports/test_crash_reporter_probes_and_retention.lua

--- ==============================================================================
--- MODULE: Crash Reporter System Probes And Retention
--- DESCRIPTION:
--- The system details taken from the diagnostics snapshot when asked for, the
--- reports the retention removes, and every line the reporter logs on the way.
--- ==============================================================================

local helpers = require("tests.helpers")

local REPORTER = "diagnostics.engine.reports.crash_reporter"
local HEALTHCHECK = "diagnostics.ui.healthcheck"

--- Loads the reporter; `ports` replaces one collaborator by module name.
local function reporting(ports, body)
	local lines, logger = {}, {}
	for _, level in ipairs({ "trace", "done", "start", "success", "error", "warn" }) do
		logger[level] = function(_, format, ...) lines[#lines + 1] = level .. " " .. string.format(format, ...) end
	end
	logger.ring_buffer_snapshot = function() return { "tail" } end
	logger.redact_message = function(text) return text end
	logger.crash_reports_dir = function() return "/c/" end
	local stubs = {
		["core.logger.engine.logger"] = logger,
		["updater.engine"] = { current_version = function() return "1" end },
		["diagnostics.engine.reports.snapshot"] = { resolve_commit = function() return "h", "git" end },
		["settings.engine.paths"] = { is_initialized = function() return true end,
			get_config_dir = function() return "/cfg" end },
		["core.fs.engine.dir"] = { try_entries = function() return {}, true end },
		["core.fs.adapters.file_system"] = { create_if_absent = function() return true, "created" end,
			remove_exact = function() return true end },
		["core.i18n.engine.i18n"] = { get = function(key) return key end },
	}
	for name, stub in pairs(ports) do stubs[name] = stub end
	local names = { REPORTER }
	for name in pairs(stubs) do names[#names + 1] = name end
	for _, name in ipairs({ HEALTHCHECK, "core.ui.engine.notifications" }) do
		if stubs[name] == nil then names[#names + 1] = name end
	end
	helpers.with_stub_scope(names, function()
		for name, stub in pairs(stubs) do package.loaded[name] = stub end
		_G.hs = { configdir = "/h", fs = { attributes = function() return true end } }
		body(require(REPORTER), lines)
	end)
end

local function probed(snapshot)
	return { [HEALTHCHECK] = { run = function(options)
		helpers.assert_eq(options, { complete_local = true })
		if snapshot == "raise" then error("probe", 0) end
		return snapshot
	end } }
end

helpers.describe("crash reporter: system details on request", function()
	helpers.it("takes them from the snapshot's sections", function()
		reporting(probed({ sections = {
			system = { os = "15.1", locale = "fr", uptime = 42 }, versions = { runtime = "1.1.1" },
			hardware = { displays = { "A", "B" } },
			developer = { modules_ok = { "m", "n" }, modules_failed = { "o", "p" } },
			issues = { warn_count = 3, err_count = 4 } } }), function(Reporter, lines)
			local record = Reporter.report("e", { system_probes = true })
			helpers.assert_eq({ record.os_version, record.hs_version, record.screen_res, record.locale, record.uptime_sec,
				record.adapters_ok, record.adapters_failed, record.session_warnings, record.session_errors },
				{ "15.1", "1.1.1", "A, B", "fr", "42", "m, n", "o, p", "3", "4" })
			helpers.assert_eq(lines, { "trace Building crash report…",
				"done Crash report built (ts=" .. record.timestamp .. ")." })
		end)
	end)

	helpers.it("keeps the defaults of empty sections", function()
		reporting(probed({ sections = {} }), function(Reporter)
			local record = Reporter.report("e", { system_probes = true })
			helpers.assert_eq({ record.os_version, record.screen_res, record.uptime_sec, record.adapters_ok,
				record.session_warnings, record.session_errors }, { "unknown", "unknown", "0", "", "unknown", "unknown" })
		end)
	end)

	helpers.it("says so when the snapshot has no sections or raises", function()
		for _, case in ipairs({
			{ {}, "error The diagnostics snapshot has no sections; the report carries no system details." },
			{ "raise", "error The diagnostics snapshot failed: probe." },
		}) do
			reporting(probed(case[1]), function(Reporter, lines)
				Reporter.report("e", { system_probes = true })
				helpers.assert_eq(lines[2], case[2])
			end)
		end
	end)

	helpers.it("asks for nothing unless the context says so", function()
		reporting({ [HEALTHCHECK] = { run = function() error("asked") end } }, function(Reporter, lines)
			Reporter.report("e", { system_probes = 1 })
			helpers.assert_eq(#lines, 2)
		end)
	end)

	helpers.it("names a commit resolution that raised and an unloadable updater", function()
		reporting({ ["updater.engine"] = "no updater",
			["diagnostics.engine.reports.snapshot"] = { resolve_commit = function() error("no git", 0) end } },
			function(Reporter, lines)
				local record = Reporter.report("e")
				helpers.assert_eq({ record.version, record.git_hash, record.commit_source },
					{ "unknown", "unknown", "unknown" })
				helpers.assert_eq(lines[2], "error Build commit resolution raised: no git.")
				helpers.assert_eq(lines[3], "warn Crash report version unavailable: no updater.")
			end)
	end)
end)

--- Saves one report with `names` in the folder; returns the deleted paths and lines.
local function saved(names, ports, body)
	local removed = {}
	ports["core.fs.engine.dir"] = ports["core.fs.engine.dir"]
		or { try_entries = function() return names, true end }
	ports["core.fs.adapters.file_system"] = ports["core.fs.adapters.file_system"] or {
		create_if_absent = function() return true, "created" end,
		remove_exact = function(path)
			removed[#removed + 1] = path
			if path:find("01-01", 1, true) then return false, "locked" end
			return true
		end,
	}
	reporting(ports, function(Reporter, lines)
		Reporter.save({ timestamp = "2026-05-05T00:00:00Z", error_msg = "e" })
		body(removed, lines)
	end)
end

helpers.describe("crash reporter: what a save logs and removes", function()
	local many = {}
	for day = 1, 28 do
		for hour = 0, 1 do many[#many + 1] = string.format("2026-01-%02dT0%d-00-00Z.json", day, hour) end
	end

	helpers.it("removes the reports past the retention and names one it cannot delete", function()
		saved(many, {}, function(removed, lines)
			helpers.assert_true(#removed > 0, "56 reports exceed the retention")
			helpers.assert_eq(removed[1]:sub(1, 3), "/c/")
			helpers.assert_eq(lines[1], "start Saving crash report to disk…")
			helpers.assert_eq(lines[2], "success Crash report saved: /c/2026-05-05T00-00-00Z.json.")
			helpers.assert_eq(lines[3], "warn Crash report '2026-01-01T00-00-00Z.json' could not be deleted by the "
				.. "retention policy: locked.")
		end)
	end)

	helpers.it("says when the folder cannot be listed", function()
		saved({}, { ["core.fs.engine.dir"] = { try_entries = function() return nil, false, "denied" end } },
			function(_, lines)
				helpers.assert_eq(lines[3], "warn Crash report retention skipped, the folder cannot be listed: denied.")
			end)
	end)

	helpers.it("says when it cannot delete at all", function()
		saved(many, { ["core.fs.adapters.file_system"] = { create_if_absent = function() return true, "created" end } },
			function(_, lines)
				helpers.assert_eq(lines[3], "error Crash report retention cannot delete: the file system adapter is "
					.. "unavailable.")
			end)
	end)

	helpers.it("saves quietly and tells nobody without a notifier", function()
		for _, notifier in ipairs({ "absent", {}, "text" }) do
			reporting({ ["core.ui.engine.notifications"] = notifier }, function(Reporter, lines)
				Reporter.prompt_user({ timestamp = "2026-05-05T00:00:00Z" })
				helpers.assert_eq(lines[1], "start Saving crash report…")
				helpers.assert_eq(lines[#lines], "success Crash report saved at '/c/2026-05-05T00-00-00Z.json'.")
			end)
		end
	end)

	helpers.it("says when the report could not be saved", function()
		reporting({ ["core.fs.adapters.file_system"] = { create_if_absent = function() return false, "denied" end },
			["core.ui.engine.notifications"] = "absent" }, function(Reporter, lines)
			Reporter.prompt_user({})
			helpers.assert_eq(lines[#lines], "warn Crash report could not be saved.")
		end)
	end)
end)
