--- tests/unit/diagnostics/engine/reports/test_crash_reporter_behaviour.lua

--- ==============================================================================
--- MODULE: Crash Reporter Behaviour (Linux)
--- DESCRIPTION:
--- The report's gathered facts, each refusal of the write, the collision bound,
--- the retention and cleanup messages, over doubles of the sink, the writer and
--- the folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local MODULE = "diagnostics.engine.reports.crash_reporter"
local Json = require("core.text.engine.json")

local function new_world(change)
	local world = { opened = {}, parts = {}, commands = {}, sent = {}, deleted = {}, live = true, mkdir = true,
		ack = true, close_ack = true, listing = {}, ring = { "l1", "l2" }, issues = { warn_count = 3, err_count = 4 },
		image = true }
	for key, value in pairs(change or {}) do world[key] = value end
	return world
end

local function with_reporter(world, body)
	local logger, lines = Doubles.logger()
	logger.session_issues = function()
		if world.issues == "raise" then error("no counters", 0) end
		return world.issues
	end
	logger.ring_buffer_snapshot = function()
		if world.ring == "raise" then error("no ring", 0) end
		return world.ring
	end
	world.lines = lines
	local sink = {
		capture_redactor = function()
			if world.no_redactor then return nil end
			return function(text)
				if world.redact_refuses then return nil end
				return text
			end, function() return world.live end
		end,
		crash_reports_dir = function()
			if world.no_dir then return "" end
			return "/logs/crash_reports"
		end,
	}
	local writer = { open = function(path, mode)
		world.opened[#world.opened + 1] = { path, mode }
		if world.open then return world.open(#world.opened) end
		local file = {
			write = function(self, text) world.parts[#world.parts + 1] = text; if world.ack == true then return true end return world.ack end,
			close = function() return world.close_ack end,
		}
		return file, nil, nil, nil, function(expected)
			world.checked = expected
			return world.image
		end
	end }
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["core.process.engine.system_commands"] = { path = function(name) return "/bin/" .. name end },
		["core.logger.engine.sink"] = sink,
		["core.fs.engine.regular_file_writer"] = writer,
		["core.fs.engine.native_directory"] = { entries = function(dir)
			world.listed = dir
			if world.listing == "raise" then error("raised listing", 0) end
			if world.listing == "absent" then return nil, "no folder" end
			return world.listing
		end },
		["core.fs.adapters.file_system"] = { delete = function(path)
			world.deleted[#world.deleted + 1] = path
			return world.delete_answer == nil or world.delete_answer
		end },
		["core.i18n.engine.i18n"] = { get = function(key) return "T:" .. key end },
		["platform.system.notifier"] = { send = function(message, opts) world.sent[#world.sent + 1] = { message, opts } end },
		["diagnostics.engine.reports.snapshot"] = { resolve_commit = function()
			if world.no_commit then error("no commit", 0) end
			return "abc123", "git"
		end },
		["settings.engine.paths"] = { get_config_dir = function()
			if world.no_config then error("no config", 0) end
			return "/cfg"
		end },
		["updater.engine.version"] = { VERSION = "2.0.0" },
		["core.fs.engine.paths"] = { driver_root = function()
			if world.no_root then error("no root", 0) end
			return "/app"
		end },
	}, { MODULE }, function()
		local real_execute = os.execute
		os.execute = function(command)
			world.commands[#world.commands + 1] = command
			return world.mkdir
		end
		local ok, err = pcall(body, require(MODULE))
		os.execute = real_execute
		if not ok then error(err, 0) end
	end)
end

local function dump(world, ...)
	local result
	local args = { ... }
	with_reporter(world, function(Reporter)
		result = Reporter.dump(args[1] or "engine", args[2] or "boom", args[3])
	end)
	return result, world.parts[1] and Json.decode(world.parts[1])
end

local function refused_world(world)
	local result = dump(world)
	helpers.assert_eq(result, false)
	helpers.assert_eq(world.sent, { { "T:crash.report.save_failed", { level = "error" } } })
	helpers.assert_eq(#world.lines, 0)
	return world
end

helpers.describe("crash report content behaviour", function()
	helpers.it("writes the gathered facts and tells where it landed", function()
		local world = new_world()
		local result, report = dump(world)
		helpers.assert_eq(result, true)
		helpers.assert_eq({ report.version, report.git_hash, report.commit_source, report.config_dir, report.script_dir },
			{ "2.0.0", "abc123", "git", "/cfg", "/app" })
		helpers.assert_eq({ report.session_warnings, report.session_errors, report.log_tail }, { "3", "4", "l1\nl2" })
		helpers.assert_eq({ report.driver, report.module, report.error_msg }, { "linux", "engine", "boom" })
		local path = world.opened[1][1]
		helpers.assert_eq(path, "/logs/crash_reports/" .. report.timestamp:gsub(":", "-") .. ".json")
		helpers.assert_eq(world.opened[1][2], "wx")
		helpers.assert_eq(world.commands, { "/bin/mkdir -p '/logs/crash_reports' 2>/dev/null" })
		helpers.assert_eq(world.checked, world.parts[1])
		helpers.assert_eq(world.lines, { "error: Crash report written: " .. path })
		helpers.assert_eq(world.sent, { { path, { title = "T:crash.report.saved_title", level = "info" } } })
	end)

	helpers.it("writes each resolver failure as its reason", function()
		local _, report = dump(new_world({ no_commit = true, no_config = true, no_root = true }))
		helpers.assert_eq(report.git_hash, "unknown (resolution failed: no commit)")
		helpers.assert_eq(report.commit_source, "unknown")
		helpers.assert_eq(report.config_dir, "unknown (resolution failed: no config)")
		helpers.assert_eq(report.script_dir, "unknown (resolution failed: no root)")
	end)

	helpers.it("defaults the session facts it cannot read and names an unavailable ring", function()
		local _, report = dump(new_world({ issues = "raise", ring = "raise" }))
		helpers.assert_eq({ report.session_warnings, report.session_errors }, { "unknown", "unknown" })
		helpers.assert_eq(report.log_tail, "unavailable: no ring")
		_, report = dump(new_world({ issues = 4, ring = 5 }))
		helpers.assert_eq({ report.session_warnings, report.log_tail }, { "unknown", "unavailable: 5" })
	end)

	helpers.it("takes only string context values", function()
		local _, report = dump(new_world(), "m", "e", { stack_trace = 4, locale = {} })
		helpers.assert_eq({ report.stack_trace, report.locale }, { "", "unknown" })
		_, report = dump(new_world(), "m", "e", "not a table")
		helpers.assert_eq(report.stack_trace, "")
	end)

	helpers.it("accepts a numeric zero mkdir status and a file handle as write acknowledgement", function()
		local world = new_world({ mkdir = 0 })
		helpers.assert_eq(dump(world), true)
		world = new_world()
		world.open = function()
			local file = {}
			function file:write(text) world.parts[#world.parts + 1] = text; return self end
			function file:close() return true end
			return file, nil, nil, nil, function() return true end
		end
		helpers.assert_eq(dump(world), true)
	end)
end)

helpers.describe("crash report refusals behaviour", function()
	helpers.it("refuses without a redactor or a folder, never touching the disk", function()
		for _, change in ipairs({ { no_redactor = true }, { no_dir = true }, { live = false }, { live = 1 },
			{ redact_refuses = true } }) do
			local world = refused_world(new_world(change))
			helpers.assert_eq({ #world.commands, #world.opened }, { 0, 0 })
		end
	end)

	helpers.it("refuses a failed folder creation", function()
		for _, status in ipairs({ false, 1, "yes" }) do
			local world = refused_world(new_world({ mkdir = status }))
			helpers.assert_eq(#world.opened, 0)
		end
	end)

	helpers.it("refuses a failed write, close or published image", function()
		for _, change in ipairs({ { ack = false }, { close_ack = false }, { image = false }, { image = "yes" } }) do
			local world = refused_world(new_world(change))
			helpers.assert_eq(#world.deleted, 0, "nothing is unlinked after a refusal")
		end
	end)

	helpers.it("refuses a writer with no published image check", function()
		local world = new_world()
		world.open = function()
			return { write = function() return true end, close = function() return true end }
		end
		refused_world(world)
	end)

	helpers.it("stops at the first non-collision refusal and accepts EEXIST by number or name", function()
		local world = new_world()
		world.open = function() return nil, "denied", 13 end
		refused_world(world)
		helpers.assert_eq(#world.opened, 1)
		for _, code in ipairs({ 17, "EEXIST" }) do
			world = new_world()
			world.open = function() return nil, "exists", code end
			refused_world(world)
			helpers.assert_eq(#world.opened, 1000, "the collision search is bounded")
			helpers.assert_contains(world.opened[1000][1], "Z-1000.json")
			helpers.assert_contains(world.opened[2][1], "Z-2.json")
		end
	end)

	helpers.it("refuses without announcing for a bad module name or error", function()
		local world = new_world()
		with_reporter(world, function(Reporter)
			helpers.assert_eq(Reporter.dump(1, "e"), false)
			helpers.assert_eq(Reporter.dump("m", 2), false)
			helpers.assert_eq(Reporter.dump("m", ""), false)
		end)
		helpers.assert_eq({ #world.sent, #world.opened }, { 0, 0 })
	end)
end)

helpers.describe("crash folder behaviour", function()
	local CrashReport = require("diagnostics.engine.reports.crash_report")

	local function over_cap()
		local listing = {}
		for index = 1, CrashReport.MAX_REPORTS + 1 do
			listing[index] = { name = string.format("2026-10-24T10-00-%02dZ.json", index), kind = "file" }
		end
		return listing
	end

	helpers.it("warns when retention cannot list or delete", function()
		for _, case in ipairs({ { "raise", "raised listing" }, { "absent", "no folder" } }) do
			local world = new_world({ listing = case[1] })
			dump(world)
			helpers.assert_eq(world.lines[2],
				"warn: Crash report retention skipped, the folder cannot be listed: " .. case[2] .. ".")
		end
		local world = new_world({ listing = over_cap(), delete_answer = false })
		dump(world)
		helpers.assert_eq(world.deleted, { "/logs/crash_reports/2026-10-24T10-00-01Z.json" })
		helpers.assert_eq(world.lines[2],
			"warn: Crash report '2026-10-24T10-00-01Z.json' could not be deleted by the retention policy.")
	end)

	helpers.it("logs the legacy cleanup from the reporter's own folder by default", function()
		local world = new_world({ listing = { { name = "crash_2026-09-01T10-00-00_a.txt", kind = "file" } } })
		with_reporter(world, function(Reporter)
			helpers.assert_eq(Reporter.remove_legacy_dumps(), 1)
		end)
		helpers.assert_eq(world.listed, "/logs/crash_reports")
		helpers.assert_eq(world.lines, { "start: Removing the legacy crash text dumps from /logs/crash_reports…",
			"info: Legacy crash dump 'crash_2026-09-01T10-00-00_a.txt' deleted.",
			"success: Legacy crash text dumps removed: 1." })
	end)

	helpers.it("says why the legacy cleanup was skipped or refused", function()
		for _, case in ipairs({
			{ "raise", "warn: Legacy crash dump cleanup skipped, the folder cannot be listed: raised listing." },
			{ "absent", "debug: Legacy crash dump cleanup skipped, no crash folder: no folder." },
		}) do
			local world = new_world({ listing = case[1] })
			with_reporter(world, function(Reporter) helpers.assert_eq(Reporter.remove_legacy_dumps("/c"), 0) end)
			helpers.assert_eq(world.lines, { case[2] })
		end
		local world = new_world({ listing = { { name = "crash_2026-09-01T10-00-00_a.txt", kind = "file" } },
			delete_answer = false })
		with_reporter(world, function(Reporter) helpers.assert_eq(Reporter.remove_legacy_dumps("/c"), 0) end)
		helpers.assert_eq(world.lines[2], "warn: Legacy crash dump 'crash_2026-09-01T10-00-00_a.txt' could not be deleted.")
	end)

	helpers.it("names its folder and counts zero when it cannot be listed", function()
		for _, listing in ipairs({ "raise", "absent" }) do
			with_reporter(new_world({ listing = listing }), function(Reporter)
				helpers.assert_eq(Reporter.get_crash_dir(), "/logs/crash_reports")
				helpers.assert_eq(Reporter.get_crash_count(), 0)
			end)
		end
		with_reporter(new_world({ listing = { { name = "2026-10-24T10-00-01Z.json", kind = "directory" } } }),
			function(Reporter) helpers.assert_eq(Reporter.get_crash_count(), 0) end)
	end)
end)

helpers.describe("crash protect behaviour", function()
	local function protect(context)
		local world = new_world()
		local answers
		with_reporter(world, function(Reporter)
			local failure = { code = 1 }
			answers = { Reporter.protect("m", function() error(failure) end, context) }
			helpers.assert_true(rawequal(answers[2], failure), "the raised value is handed back")
		end)
		return Json.decode(world.parts[1]), answers
	end

	helpers.it("keeps the caller's stack trace and dumps the raised value as text", function()
		local report = protect({ stack_trace = "given", locale = "fr" })
		helpers.assert_eq({ report.stack_trace, report.locale, report.module }, { "given", "fr", "m" })
		helpers.assert_contains(report.error_msg, "table: ")
		report = protect(nil)
		helpers.assert_contains(report.stack_trace, "stack traceback")
	end)

	helpers.it("answers a successful call without writing anything", function()
		local world = new_world()
		with_reporter(world, function(Reporter)
			helpers.assert_eq({ Reporter.protect("m", function() return false end) }, { true, false })
			helpers.assert_eq({ Reporter.protect("m", nil) }, { false, "fn is not a function" })
		end)
		helpers.assert_eq(#world.opened, 0)
	end)
end)
