--- tests/unit/core/logger/test_sink_retention.lua

--- ==============================================================================
--- MODULE: Log Retention Purge Without find
--- DESCRIPTION:
--- The logger sink deletes rolled log files past the retention window at
--- install and at every date rollover, in this process.
---
--- ROOT CAUSE ENCODED:
--- The purge forked `find <dir> -maxdepth 1 -type f -name '<prefix>*.log'
--- -mtime +N -delete` once per prefix: two forks at every daemon start (measured
--- with `ergopti_hotstrings.lua --help`, before any boot stage) and two more on
--- the logging path itself at each midnight rollover. The in-process sweep
--- restricts that historical selection to generated daily names and the
--- retired topical sub-files: regular files directly in the folder, never a link
--- or folder; a daily file older than the calendar cutoff, a retired topical
--- file whatever its age (one daily log, maintainer decision 2026-11-25).
---
--- FEATURES & RATIONALE:
--- 1. Differential: expected generated files are selected by GNU find before
---    the sink runs, then restricted to the names the application owns.
--- 2. No fork: a rollover purge spawns nothing, and an install forks only its
---    folder creation.
--- 3. Never fatal: a folder the kernel refuses to list is reported on stderr and
---    the sink keeps logging.
--- ==============================================================================

local helpers = require("tests.helpers")
local Shell = require("core.process.adapters.shell_runner")

local ON_WINDOWS = package.config:sub(1, 1) == "\\"
local DAY = 86400

--- A logger double exposing only the core's sink contract.
--- @return table logger
local function fake_logger()
	local logger = {}
	function logger.set_sink(callback) logger.emit = callback end
	function logger.enable_repeat_collapsing() end
	function logger.disable_repeat_collapsing() end
	return logger
end

--- The privacy identity the sink admits before any output.
local IDENTITY = { home = "/home/fixture-user", user = "fixture-user" }

--- Creates an empty file and sets its modification time (and the link's own
--- time for a symbolic link).
--- @param path string
--- @param age number Seconds before now.
local function aged(path, age)
	local stamp = "@" .. tostring(os.time() - age)
	assert(Shell.run("touch -h -d " .. Shell.quote(stamp) .. " " .. Shell.quote(path)))
end

--- Builds a log folder whose entries straddle the retention window.
--- @param days number Retention days.
--- @return string dir
local function fixture(days)
	local dir = os.tmpname()
	os.remove(dir)
	assert(Shell.run(helpers.program("mkdir") .. " -p " .. Shell.quote(dir .. "/Ergoptia_folder.log")))
	local old, recent = (days + 1) * DAY + 3600, (days + 1) * DAY - 3600
	local files = {
		["Ergoptia_2000-01-01.log"] = old, ["Ergoptia_errors_2000-01-01.log"] = old,
		["ErgoptiPlus_hotstrings.log"] = old, ["Ergoptia_.log"] = old, ["Ergoptia_2099-01-02.log"] = recent,
		["Ergoptia_errors_2099-01-02.log"] = recent, ["Ergoptia_2000-01-01.log.bak"] = old,
		["other_2000-01-01.log"] = old, [".Ergoptia_hidden.log"] = old, ["Ergoptia_line\nbreak.log"] = old,
		["Ergoptia_ancient.log"] = 400 * DAY,
	}
	for name, age in pairs(files) do
		local file = assert(io.open(dir .. "/" .. name, "w")); assert(file:close())
		aged(dir .. "/" .. name, age)
	end
	local target = dir .. "/Ergoptia_2000-01-01.log"
	assert(Shell.run("ln -s " .. Shell.quote(target) .. " " .. Shell.quote(dir .. "/Ergoptia_link.log")))
	aged(dir .. "/Ergoptia_link.log", old)
	aged(dir .. "/Ergoptia_folder.log", old)
	return dir
end

--- Every name in a folder, sorted.
--- @param dir string
--- @return table names
local function names(dir)
	local list = {}
	for _, entry in ipairs(assert(require("core.fs.engine.native_directory").entries(dir))) do list[#list + 1] = entry.name end
	table.sort(list)
	return list
end

--- Generated files GNU find selects with the sink's former command lines.
--- @param dir string
--- @param days number
--- @return table set
local function find_selection(dir, days)
	local selected = {}
	local topical = {}
	for _, name in ipairs(require("core.fs._generated.app_dirs").files.retired_topical_logs) do topical[name] = true end
	-- The retired topical names keep the prefix of their time (ErgoptiPlus_).
	for _, prefix in ipairs({ "Ergoptia_", "Ergoptia_errors_", "ErgoptiPlus_" }) do
		local pipe = assert(io.popen(string.format("/usr/bin/find %s -maxdepth 1 -type f -name %s -mtime +%d -print0",
			Shell.quote(dir), Shell.quote(prefix .. "*.log"), days)))
		for path in pipe:read("*a"):gmatch("([^%z]+)%z") do
			local name = path:sub(#dir + 2)
			if topical[name] or name:match("^Ergoptia_%d%d%d%d%-%d%d%-%d%d%.log$")
				or name:match("^Ergoptia_errors_%d%d%d%d%-%d%d%-%d%d%.log$") then selected[name] = true end
		end
		pipe:close()
	end
	return selected
end

--- Counts io.popen and os.execute calls and their commands while body runs.
--- @param body function
--- @return table commands
local function forks_during(body)
	local commands = {}
	local popen, execute = io.popen, os.execute
	io.popen = function(command, ...) commands[#commands + 1] = command; return popen(command, ...) end
	os.execute = function(command, ...) commands[#commands + 1] = command; return execute(command, ...) end
	local ok, err = pcall(body)
	io.popen, os.execute = popen, execute
	if not ok then error(err, 0) end
	return commands
end




-- ==========================================
-- ==========================================
-- ======= 1/ Same deletions as find ========
-- ==========================================
-- ==========================================

helpers.describe("log retention purge deletes aged generated files", function()
	helpers.it("uses local calendar days through both New York DST changes", function()
		if ON_WINDOWS then return end
		local root = os.tmpname(); os.remove(root); assert(Shell.run(helpers.program("mkdir") .. " -p " .. Shell.quote(root)))
		local fixture = helpers.driver_root() .. "/tests/fixtures/core/native_logger_dst_retention.lua"
		local command = "TZ=America/New_York " .. Shell.quote(assert(arg and arg[-1])) .. " "
			.. Shell.quote(fixture) .. " " .. Shell.quote(root)
		local result = os.execute(command)
		assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(root)))
		helpers.assert_true(result == true or result == 0, "native DST retention fixture must pass")
	end)
	helpers.it("keeps the cutoff calendar day and rejects invalid dated names", function()
		if ON_WINDOWS then return end
		local days = require("core.timing.engine.timings").count("logger", "retention_days")
		local calendar = os.date("*t"); calendar.day = calendar.day - days
		calendar.hour, calendar.min, calendar.sec, calendar.isdst = 12, 0, 0, nil
		local cutoff = os.time(calendar)
		calendar = os.date("*t", cutoff); calendar.day = calendar.day - 1; calendar.isdst = nil
		local older = os.time(calendar)
		local dir = os.tmpname(); os.remove(dir); assert(Shell.run(helpers.program("mkdir") .. " -p " .. Shell.quote(dir)))
		local function put(name)
			local path = dir .. "/" .. name; local f = assert(io.open(path, "wb")); assert(f:write("marker")); assert(f:close())
			return path
		end
		local kept = put("Ergoptia_" .. os.date("%Y-%m-%d", cutoff) .. ".log")
		local expired = put("Ergoptia_errors_" .. os.date("%Y-%m-%d", older) .. ".log")
		local invalid = put("Ergoptia_2000-02-30.log")
		local Sink, logger = helpers.load_module("core.logger.engine.sink"), fake_logger()
		local ok, err = pcall(function()
			helpers.assert_true(Sink.install(logger, { log_dir = dir, redaction_context = IDENTITY }))
			local f = assert(io.open(kept, "rb")); assert(f:close())
			f = assert(io.open(invalid, "rb")); assert(f:close())
			helpers.assert_nil(io.open(expired, "rb"))
		end)
		Sink.uninstall(logger); assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(dir)))
		if not ok then error(err, 0) end
	end)
	helpers.it("uses the daily filename date despite contrary native modification times", function()
		if ON_WINDOWS then return end
		local dir = os.tmpname(); os.remove(dir); assert(Shell.run(helpers.program("mkdir") .. " -p " .. Shell.quote(dir)))
		local future, old = dir .. "/Ergoptia_2099-01-01.log", dir .. "/Ergoptia_2000-01-01.log"
		for _, path in ipairs({ future, old }) do local f = assert(io.open(path, "wb")); assert(f:write("marker")); assert(f:close()) end
		aged(future, 400 * DAY)
		local Sink, logger = helpers.load_module("core.logger.engine.sink"), fake_logger()
		local ok, err = pcall(function()
			helpers.assert_true(Sink.install(logger, { log_dir = dir, redaction_context = IDENTITY }))
			local f = assert(io.open(future, "rb")); helpers.assert_eq(f:read("*a"), "marker"); assert(f:close())
			helpers.assert_nil(io.open(old, "rb"))
		end)
		Sink.uninstall(logger); assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(dir)))
		if not ok then error(err, 0) end
	end)
	helpers.it("keeps foreign prefix-matching files during real installation", function()
		if ON_WINDOWS then return end
		local days = require("core.timing.engine.timings").count("logger", "retention_days")
		local dir = fixture(days)
		local foreign = dir .. "/Ergoptia_notes.log"
		local file = assert(io.open(foreign, "wb")); assert(file:write("user notes")); assert(file:close())
		aged(foreign, (days + 2) * DAY)
		local Sink, logger = helpers.load_module("core.logger.engine.sink"), fake_logger()
		local ok, err = pcall(function()
			helpers.assert_true(Sink.install(logger, { log_dir = dir, redaction_context = IDENTITY }))
			local kept = assert(io.open(foreign, "rb")); helpers.assert_eq(kept:read("*a"), "user notes"); assert(kept:close())
			helpers.assert_nil(io.open(dir .. "/Ergoptia_2000-01-01.log", "rb"))
			helpers.assert_nil(io.open(dir .. "/ErgoptiPlus_hotstrings.log", "rb"))
		end)
		Sink.uninstall(logger)
		assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(dir)))
		if not ok then error(err, 0) end
	end)

	-- The topical sub-files were retired: every line they held is in the daily
	-- log, so the sweep removes them on its first run, written today or not.
	helpers.it("linux-retired-topical-cleanup: a retired topical file is removed at install whatever its age", function()
		if ON_WINDOWS then return end
		local dir = os.tmpname()
		os.remove(dir)
		assert(Shell.run(helpers.program("mkdir") .. " -p " .. Shell.quote(dir)))
		local now = os.date("*t")
		local since_midnight = now.hour * 3600 + now.min * 60 + now.sec
		local stale, fresh = dir .. "/ErgoptiPlus_hotstrings.log", dir .. "/ErgoptiPlus_gestures.log"
		for _, path in ipairs({ stale, fresh }) do
			local file = assert(io.open(path, "w")); assert(file:write("a line\n")); assert(file:close())
		end
		aged(stale, since_midnight + 60)
		local Sink, logger = helpers.load_module("core.logger.engine.sink"), fake_logger()
		local ok, err = pcall(function()
			helpers.assert_true(Sink.install(logger, { log_dir = dir, redaction_context = IDENTITY }))
			helpers.assert_nil(io.open(stale, "rb"), "yesterday's retired topical file must be removed")
			helpers.assert_nil(io.open(fresh, "rb"), "today's retired topical file must be removed too")
		end)
		Sink.uninstall(logger)
		assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(dir)))
		if not ok then error(err, 0) end
	end)

	-- The app was ErgoptiPlus until 1.2.0 (decision D9): its daily logs match
	-- neither current prefix, so without files.retired_prefixes no sweep would
	-- ever reach them. The first sweep removes them, today's included.
	helpers.it("linux-retired-prefix-cleanup: the daily logs of the former app name go at install", function()
		if ON_WINDOWS then return end
		local AppDirs = require("core.fs._generated.app_dirs")
		local listed = table.concat(AppDirs.files.retired_prefixes, "|")
		helpers.assert_true(("|" .. listed .. "|"):find("|ErgoptiPlus_|", 1, true) ~= nil, "the 1.1.x prefix stays retired")
		helpers.assert_true(("|" .. listed .. "|"):find("|ErgoptiPlus_errors_|", 1, true) ~= nil, "the 1.1.x errors prefix stays retired")
		local dir = os.tmpname()
		os.remove(dir)
		assert(Shell.run(helpers.program("mkdir") .. " -p " .. Shell.quote(dir .. "/ErgoptiPlus_2026-01-03.log")))
		local today = os.date("%Y-%m-%d")
		local old = { "ErgoptiPlus_" .. today .. ".log", "ErgoptiPlus_errors_" .. today .. ".log", "ErgoptiPlus_2026-01-02.log" }
		for _, name in ipairs(old) do
			local file = assert(io.open(dir .. "/" .. name, "w")); assert(file:write("former app line\n")); assert(file:close())
		end
		local foreign = dir .. "/ErgoptiPlus_notes.log"
		local file = assert(io.open(foreign, "w")); assert(file:write("user notes")); assert(file:close())
		local Sink, logger = helpers.load_module("core.logger.engine.sink"), fake_logger()
		local ok, err = pcall(function()
			helpers.assert_true(Sink.install(logger, { log_dir = dir, redaction_context = IDENTITY }))
			for _, name in ipairs(old) do
				helpers.assert_nil(io.open(dir .. "/" .. name, "rb"), name .. " must be removed by the first sweep")
			end
			local kept = assert(io.open(foreign, "rb")); helpers.assert_eq(kept:read("*a"), "user notes"); assert(kept:close())
			helpers.assert_true(Shell.run("test -d " .. Shell.quote(dir .. "/ErgoptiPlus_2026-01-03.log")), "a folder is kept")
			local current = assert(io.open(dir .. "/Ergoptia_" .. today .. ".log", "rb")); assert(current:close())
		end)
		Sink.uninstall(logger)
		assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(dir)))
		if not ok then error(err, 0) end
	end)

	helpers.it("removes only aged regular generated files at install without find", function()
		if ON_WINDOWS then print("  SKIP native POSIX purge: Windows has no GNU find or symbolic links here"); return end
		local days = require("core.timing.engine.timings").count("logger", "retention_days")
		local dir = fixture(days)
		local Sink = helpers.load_module("core.logger.engine.sink")
		local logger = fake_logger()
		local ok, err = pcall(function()
			local before = names(dir)
			local expected_deleted = find_selection(dir, days)
			helpers.assert_true(expected_deleted["Ergoptia_2000-01-01.log"] and expected_deleted["ErgoptiPlus_hotstrings.log"]
				and not expected_deleted["Ergoptia_line\nbreak.log"] and not expected_deleted["Ergoptia_link.log"],
				"the fixture distinguishes generated names from foreign files and links")
			local commands = forks_during(function()
				helpers.assert_eq(Sink.install(logger, { log_dir = dir, redaction_context = IDENTITY }), true)
			end)
			for _, command in ipairs(commands) do
				helpers.assert_true(command:match("^" .. helpers.program("mkdir") .. " %-p ") ~= nil, "install forks only its folder creation: " .. command)
			end
			local expected = {}
			for _, name in ipairs(before) do if not expected_deleted[name] then expected[#expected + 1] = name end end
			-- Today's pair, opened by the install, was never a candidate.
			local today = os.date("%Y-%m-%d")
			for _, name in ipairs({ "Ergoptia_" .. today .. ".log", "Ergoptia_errors_" .. today .. ".log" }) do
				local listed = false
				for _, kept in ipairs(expected) do listed = listed or kept == name end
				if not listed then expected[#expected + 1] = name end
			end
			table.sort(expected)
			helpers.assert_eq(names(dir), expected)
		end)
		Sink.uninstall(logger)
		assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(dir)))
		if not ok then error(err, 0) end
	end)

	helpers.it("purges at a date rollover with zero io.popen or os.execute", function()
		if ON_WINDOWS then print("  SKIP native POSIX purge: Windows has no GNU find or symbolic links here"); return end
		local days = require("core.timing.engine.timings").count("logger", "retention_days")
		local dir = os.tmpname()
		os.remove(dir)
		assert(Shell.run(helpers.program("mkdir") .. " -p " .. Shell.quote(dir)))
		local Sink = helpers.load_module("core.logger.engine.sink")
		local logger = fake_logger()
		local stdout, date = io.stdout, os.date
		local ok, err = pcall(function()
			helpers.assert_eq(Sink.install(logger, { log_dir = dir, redaction_context = IDENTITY }), true)
			local stale = dir .. "/Ergoptia_2000-01-01.log"
			local file = assert(io.open(stale, "w")); assert(file:close())
			aged(stale, (days + 2) * DAY)
			io.stdout = { write = function() return true end, flush = function() return true end }
			-- The next line belongs to another day: the sink rolls over and purges.
			os.date = function(format, ...)
				if format == "%Y-%m-%d" and select("#", ...) == 0 then return "2099-01-01" end
				return date(format, ...)
			end
			local commands = forks_during(function() logger.emit("2099-01-01 00:00:00:000 [INFO] [probe] rollover", "info") end)
			os.date, io.stdout = date, stdout
			helpers.assert_eq(commands, {}, "the rollover purge forks nothing")
			helpers.assert_nil(io.open(stale, "r"), "the aged file was purged at the rollover")
		end)
		os.date, io.stdout = date, stdout
		Sink.uninstall(logger)
		assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(dir)))
		if not ok then error(err, 0) end
	end)
end)




-- ==========================================
-- ==========================================
-- ======= 2/ Never fatal ===================
-- ==========================================
-- ==========================================

helpers.describe("log retention purge reports a refused folder and keeps logging", function()
	helpers.it("linux-log-purge-delete-error: an exceptional delete cannot prevent sink installation", function()
		local dir = os.tmpname()
		os.remove(dir)
		assert(Shell.run(helpers.program("mkdir") .. " -p " .. Shell.quote(dir)))
		local previous = package.loaded["core.fs.engine.native_directory"]
		local real = require("core.fs.engine.native_directory")
		package.loaded["core.fs.engine.native_directory"] = {
			entries = function() return { { name = "Ergoptia_2000-01-01.log", kind = "file" } } end,
			join = real.join,
			stat = function() return { kind = "file", modified = 0 } end,
		}
		local Sink = helpers.load_module("core.logger.engine.sink")
		package.loaded["core.fs.engine.native_directory"] = previous
		local logger, stderr, original_remove, reported = fake_logger(), io.stderr, os.remove, {}
		io.stderr = { write = function(_, text) reported[#reported + 1] = text; return true end }
		os.remove = function(path)
			if path == dir .. "/Ergoptia_2000-01-01.log" then error("controlled delete failure") end
			return original_remove(path)
		end
		local ok, result = pcall(Sink.install, logger, { log_dir = dir, redaction_context = IDENTITY })
		io.stderr, os.remove = stderr, original_remove
		Sink.uninstall(logger)
		helpers.load_module("core.logger.engine.sink")
		assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(dir)))
		helpers.assert_true(ok and result == true, "delete failure must not prevent logging")
		helpers.assert_eq(#reported, 1)
		helpers.assert_true(reported[1]:find("retention purge could not delete", 1, true) ~= nil)
	end)
	helpers.it("linux-log-purge-stat-error: a native metadata exception cannot prevent sink installation", function()
		local dir = os.tmpname()
		os.remove(dir)
		assert(Shell.run(helpers.program("mkdir") .. " -p " .. Shell.quote(dir)))
		local previous = package.loaded["core.fs.engine.native_directory"]
		local real = require("core.fs.engine.native_directory")
		package.loaded["core.fs.engine.native_directory"] = {
			entries = function() return { { name = "Ergoptia_2000-01-01.log", kind = "file" } } end,
			join = real.join,
			stat = function() error("controlled metadata failure") end,
		}
		local Sink = helpers.load_module("core.logger.engine.sink")
		package.loaded["core.fs.engine.native_directory"] = previous
		local logger, stderr, reported = fake_logger(), io.stderr, {}
		io.stderr = { write = function(_, text) reported[#reported + 1] = text; return true end }
		local ok, result = pcall(Sink.install, logger, { log_dir = dir, redaction_context = IDENTITY })
		io.stderr = stderr
		Sink.uninstall(logger)
		helpers.load_module("core.logger.engine.sink")
		assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(dir)))
		helpers.assert_true(ok and result == true, "metadata failure must not prevent logging")
		helpers.assert_eq(#reported, 1)
		helpers.assert_true(reported[1]:find("retention purge could not inspect", 1, true) ~= nil)
	end)
	helpers.it("writes one redacted stderr line when the folder cannot be listed", function()
		local dir = os.tmpname()
		os.remove(dir)
		assert(Shell.run(helpers.program("mkdir") .. " -p " .. Shell.quote(dir)))
		local uv = require("luv")
		local refusing = setmetatable({
			fs_opendir = function() return nil, "EIO: i/o error", "EIO" end,
		}, { __index = uv })
		local previous = package.loaded["core.fs.engine.native_directory"]
		local Walker = helpers.load_module_with_dependency("core.fs.engine.native_directory", "luv", refusing)
		package.loaded["core.fs.engine.native_directory"] = Walker
		local Sink = helpers.load_module("core.logger.engine.sink")
		package.loaded["core.fs.engine.native_directory"] = previous
		local logger = fake_logger()
		local stderr = io.stderr
		local reported = {}
		io.stderr = { write = function(_, text) reported[#reported + 1] = text; return true end }
		local ok, err = pcall(function()
			helpers.assert_eq(Sink.install(logger, { log_dir = dir, redaction_context = IDENTITY }), true,
				"a refused purge never degrades the file sink")
		end)
		io.stderr = stderr
		Sink.uninstall(logger)
		helpers.load_module("core.logger.engine.sink")
		assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(dir)))
		if not ok then error(err, 0) end
		helpers.assert_eq(#reported, 1)
		helpers.assert_true(reported[1]:find("retention purge could not list", 1, true) ~= nil
			and reported[1]:find("EIO", 1, true) ~= nil, reported[1])
	end)

	-- Main installs the sink before it parses --help, which must answer where
	-- luv is absent; the backend's own refusal is then one more reported purge.
	helpers.it("reports a runtime without the native directory backend and still installs", function()
		local dir = os.tmpname()
		os.remove(dir)
		assert(Shell.run(helpers.program("mkdir") .. " -p " .. Shell.quote(dir)))
		local previous = package.loaded["core.fs.engine.native_directory"]
		local Walker = helpers.load_module_with_dependency("core.fs.engine.native_directory", "luv", false)
		package.loaded["core.fs.engine.native_directory"] = Walker
		local Sink = helpers.load_module("core.logger.engine.sink")
		package.loaded["core.fs.engine.native_directory"] = previous
		local logger = fake_logger()
		local stderr = io.stderr
		local reported = {}
		io.stderr = { write = function(_, text) reported[#reported + 1] = text; return true end }
		local ok, err = pcall(function()
			helpers.assert_eq(Sink.install(logger, { log_dir = dir, redaction_context = IDENTITY }), true,
				"a purge without its backend never refuses the file sink")
		end)
		io.stderr = stderr
		Sink.uninstall(logger)
		helpers.load_module("core.logger.engine.sink")
		assert(Shell.run(helpers.program("rm") .. " -rf -- " .. Shell.quote(dir)))
		if not ok then error(err, 0) end
		helpers.assert_eq(#reported, 1)
		helpers.assert_true(reported[1]:find("retention purge could not list", 1, true) ~= nil
			and reported[1]:find("luv", 1, true) ~= nil, reported[1])
	end)
end)
