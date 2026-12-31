--- tests/unit/core/logger/engine/sink/test_folder_and_purge.lua

--- ==============================================================================
--- MODULE: Logger Folder Creation and Retention Tests
--- DESCRIPTION:
--- The logs folder may be a link, live on another volume or be refused, and the
--- purge deletes files. These cases pin which folders are created, what is
--- answered when one cannot be, exactly which files the purge removes, and that
--- a purge which could not be scheduled or stopped is never passed over.
--- ==============================================================================

local helpers = require("tests.helpers")
local AppDirs = require("core.fs._generated.app_dirs")

local OWNERS = {
	"core.logger.engine.logger", "core.logger.engine", "core.logger.adapters.log_transport", "hs", "tests.stubs.hs",
}

--- Loads the real logger over an injected filesystem and timer. Every line it
--- writes is observed without its timestamp; no file is opened.
--- @param native table hs overrides ({ fs, timer }).
--- @param callback function Receives the logger and the observed lines.
local function with_logger(native, callback)
	helpers.with_stub_scope(OWNERS, function()
		local lines = {}
		package.loaded["core.logger.adapters.log_transport"] = {
			start = function() return true end, stop = function() return true end,
		}
		local logger = helpers.load_with_stubs("core.logger.engine.logger")
		_G.hs.fs, _G.hs.timer = native.fs, native.timer
		local original_open, original_print = io.open, _G.print
		io.open = function() return nil, "no file in this fixture" end
		_G.print = function() end
		local ok, err = xpcall(function()
			logger.set_level("DEBUG")
			logger.set_sink(function(line) lines[#lines + 1] = line:sub(25) end)
			callback(logger, lines)
		end, debug.traceback)
		io.open, _G.print = original_open, original_print
		if not ok then error(err, 0) end
	end)
end

--- A timer port that records its delays and hands out the given handles.
local function recording_timer(handles)
	local timer = { delays = {}, callbacks = {} }
	timer.doAfter = function(delay, callback)
		timer.delays[#timer.delays + 1] = delay
		timer.callbacks[#timer.callbacks + 1] = callback
		return handles and handles[#timer.delays] or { stop = function() return true end }
	end
	return timer
end

helpers.describe("logger folder", function()
	--- Initializes one folder and returns what was created and answered.
	local function created(dir, fs)
		local asked, answer, lines = {}, nil, nil
		local native_mkdir = fs.mkdir
		fs.mkdir = function(path)
			asked[#asked + 1] = path
			return native_mkdir(path)
		end
		with_logger({ fs = fs, timer = recording_timer() }, function(logger, observed)
			answer = table.pack(logger.init_log_path(dir))
			lines = observed
			helpers.assert_eq(logger.logs_dir(), dir:gsub("/$", "") .. "/")
		end)
		return asked, answer, lines
	end

	helpers.it("creates each missing level in order, absolute or relative", function()
		local asked, answer, lines = created("/a/b/logs", { mkdir = function() return true end })
		helpers.assert_eq(asked, { "/a/", "/a/b/", "/a/b/logs/" })
		helpers.assert_eq({ answer[1], answer[2] }, { true })
		helpers.assert_eq(lines, {})
		helpers.assert_eq(created("logs/x/", { mkdir = function() return true end }), { "logs/", "logs/x/" })
	end)

	helpers.it("accepts a level that already exists, whether mkdir refuses or raises", function()
		for _, mkdir in ipairs({ function() return nil, "File exists" end, function() error("File exists", 0) end }) do
			local asked, answer = created("/a/b/", {
				mkdir = mkdir, attributes = function(path) return { path = path, mode = "directory" } end,
			})
			helpers.assert_eq(asked, { "/a/", "/a/b/" })
			helpers.assert_eq({ answer[1], answer[2] }, { true })
		end
	end)

	helpers.it("stops at the first level it cannot create and names the cause", function()
		local link_asked = {}
		for _, case in ipairs({
			{ mkdir = function() return nil, "Permission denied" end, detail = "cannot create /a/b/: Permission denied" },
			{ mkdir = function() error("volume gone", 0) end, detail = "cannot create /a/b/: volume gone" },
			{ mkdir = function() return nil, "x" end, attributes = function() error("no stat") end,
				detail = "cannot create /a/b/: x" },
			{ mkdir = function() return nil, "x" end, link = function() return { mode = "directory" } end,
				detail = "cannot create /a/b/: x" },
			{ mkdir = function() return nil, "x" end, link = function() error("no lstat") end,
				detail = "cannot create /a/b/: x" },
			{ mkdir = function() return nil, "x" end,
				link = function(path) link_asked[#link_asked + 1] = path return { mode = "link" } end,
				detail = "/a/b/ is a symbolic link whose target does not exist" },
		}) do
			local asked, answer, lines = created("/a/b/logs/", {
				mkdir = function(path) if path == "/a/" then return true end return case.mkdir(path) end,
				attributes = case.attributes or function() return nil end,
				symlinkAttributes = case.link,
			})
			helpers.assert_eq(asked, { "/a/", "/a/b/" }, case.detail)
			helpers.assert_eq({ answer[1], answer[2] }, { false, case.detail })
			helpers.assert_eq(lines, { "[ERROR] [logger] Log folder /a/b/logs/ is unusable (" .. case.detail .. ")." })
		end
		helpers.assert_eq(link_asked, { "/a/b" }, "lstat takes the link itself, without a trailing slash")
	end)

	helpers.it("keeps the current folder when none is given", function()
		with_logger({ timer = recording_timer() }, function(logger)
			for _, dir in ipairs({ "", 5, false }) do
				local usable, detail = logger.init_log_path(dir)
				helpers.assert_eq({ usable, detail }, { false, "log_dir must be a non-empty string" })
			end
			helpers.assert_eq(logger.logs_dir(), logger.FALLBACK_LOG_DIR)
			helpers.assert_eq({ logger.init_log_path("/no/fs/port") }, { true })
			helpers.assert_eq(logger.crash_reports_dir(), "/no/fs/port/" .. AppDirs.crash_reports_dir .. "/")
		end)
	end)
end)

helpers.describe("logger purge schedule", function()
	helpers.it("defers one purge by five seconds with the retention it was given, 14 days by default", function()
		for _, case in ipairs({ { nil, 14 }, { 30, 30 } }) do
			local timer = recording_timer()
			with_logger({ timer = timer }, function(logger)
				local purged = {}
				logger._purge_old_logs = function(...) purged[#purged + 1] = { ... } end
				logger.init_log_path("/logs", case[1])
				helpers.assert_eq(timer.delays, { 5.0 })
				helpers.assert_eq(purged, {}, "the purge stays off the boot path")
				timer.callbacks[1]()
				helpers.assert_eq(purged, { { "/logs/", case[2] } })
			end)
		end
	end)

	helpers.it("purges inline when the runtime has no timer", function()
		for _, timer in ipairs({ false, {} }) do
			with_logger({ timer = timer or nil }, function(logger, lines)
				local purged = 0
				logger._purge_old_logs = function() purged = purged + 1 end
				logger.init_log_path("/logs")
				helpers.assert_eq(purged, 1)
				helpers.assert_eq(lines, {})
			end)
		end
	end)

	helpers.it("logs a purge that could not be scheduled, without losing the folder", function()
		for _, case in ipairs({
			{ function() error("no run loop", 0) end,
				"[ERROR] [logger] Old-log purge could not be scheduled for \"/logs/\": no run loop." },
			{ function() return nil end,
				"[ERROR] [logger] Old-log purge was not scheduled for \"/logs/\" — timer constructor returned no handle." },
		}) do
			with_logger({ timer = { doAfter = case[1] } }, function(logger, lines)
				local purged = 0
				logger._purge_old_logs = function() purged = purged + 1 end
				helpers.assert_eq({ logger.init_log_path("/logs") }, { true })
				helpers.assert_eq(lines, { case[2] })
				helpers.assert_eq(purged, 0)
				helpers.assert_eq({ logger.start_async_sink({}) }, { true }, "no timer is left to stop")
			end)
		end
	end)

	helpers.it("logs a purge that raises", function()
		local timer = recording_timer()
		with_logger({ timer = timer }, function(logger, lines)
			logger._purge_old_logs = function() error("walk failed", 0) end
			logger.init_log_path("/logs")
			timer.callbacks[1]()
			helpers.assert_eq(lines[1]:match("^[^\n]*"),
				"[ERROR] [logger] Old-log purge failed for \"/logs/\": walk failed")
		end)
	end)
end)

helpers.describe("logger purge handoff", function()
	--- Hands retention to the native worker while one purge timer is pending.
	local function handoff(handle)
		local started, detail, again
		with_logger({ timer = recording_timer({ handle }) }, function(logger)
			logger.init_log_path("/logs")
			started, detail = logger.start_async_sink({})
			if not started and type(handle) == "table" and handle.repair then
				handle.repair()
				again = logger.start_async_sink({})
			end
		end)
		return started, detail, again
	end

	helpers.it("stops the pending timer with itself as receiver and requires proof", function()
		local calls = {}
		local handle = { stop = function(self) calls[#calls + 1] = self end,
			running = function(self) calls[#calls + 1] = self return false end }
		helpers.assert_eq(handoff(handle), true)
		helpers.assert_eq({ #calls, calls[1] == handle, calls[2] == handle }, { 2, true, true })
		helpers.assert_eq(handoff({ stop = function() return true end, running = false }), true)
		helpers.assert_eq(handoff({ stop = function() return nil end }), true, "a double without a state")
	end)

	helpers.it("refuses the handoff while the timer may still fire, and accepts it once stopped", function()
		for _, case in ipairs({
			{ { stop = function() return true end, running = function() return true end }, "true" },
			{ { stop = function() return true end, running = true }, "true" },
			{ { stop = function() return true end, running = function() error("dead") end }, "true" },
			{ { stop = function() return false end }, nil },
			{ { stop = function() error("refused", 0) end }, "refused" },
			{ { stop = 5 }, "5" },
		}) do
			local handle = case[1]
			handle.repair = function() handle.stop, handle.running = function() return true end, false end
			local started, detail, again = handoff(handle)
			helpers.assert_eq(started, false)
			helpers.assert_eq(detail:match("^purge timer 1 refused exact stop: ") ~= nil, true, detail)
			if case[2] then helpers.assert_eq(detail:match(": (.*)$"), case[2]) end
			helpers.assert_eq(again, true, "the retained timer is retried")
		end
	end)

	helpers.it("names the first of several refusals and still stops the others", function()
		local stopped = 0
		local refusing = { stop = function() return true end, running = true }
		local obeying = { stop = function() stopped = stopped + 1 return true end }
		with_logger({ timer = recording_timer({ obeying, refusing, obeying }) }, function(logger)
			for _ = 1, 3 do logger.init_log_path("/logs") end
			local started, detail = logger.start_async_sink({})
			helpers.assert_eq({ started, detail }, { false, "purge timer 2 refused exact stop: true" })
			helpers.assert_eq(stopped, 2)
			refusing.running = false
			helpers.assert_eq(logger.start_async_sink({}), true)
			helpers.assert_eq(stopped, 2, "a stopped timer is not stopped twice")
		end)
	end)

	helpers.it("forgets a timer that already fired, even inside its constructor", function()
		local touched = 0
		local handle = { stop = function() touched = touched + 1 return false end }
		for _, immediate in ipairs({ true, false }) do
			local pending = nil
			with_logger({ timer = { doAfter = function(_, callback)
				if immediate then callback() else pending = callback end
				return handle
			end } }, function(logger)
				logger._purge_old_logs = function() end
				logger.init_log_path("/logs")
				if pending then pending() end
				helpers.assert_eq(logger.start_async_sink({}), true)
			end)
		end
		helpers.assert_eq(touched, 0)
	end)
end)

--- Runs the real purge over a listing; returns removals and logged lines.
local function purge(options)
	local removed, observed = {}, nil
	local state = { "directory object" }
	local index = 0
	local fs = {
		dir = options.dir or function(path)
			helpers.assert_eq(path, "/logs/")
			return function(given)
				assert(given == state, "hs.fs.dir's iterator needs its directory object")
				index = index + 1
				if options.walk_error and index > #options.names then error(options.walk_error, 0) end
				return options.names[index]
			end, state
		end,
		symlinkAttributes = options.lstat or function() return { mode = "file" } end,
	}
	if options.lstat == false then fs.symlinkAttributes = nil end
	with_logger({ fs = fs }, function(logger, lines)
		local original_remove, original_time = os.remove, os.time
		local noon = original_time({ year = 2026, month = 3, day = 15, hour = 12 })
		os.remove = options.remove or function(path) removed[#removed + 1] = path return true end
		os.time = function(when) return when and original_time(when) or noon end
		local ok, err = pcall(logger._purge_old_logs, "/logs/", options.days)
		os.remove, os.time = original_remove, original_time
		if not ok then error(err, 0) end
		observed = lines
	end)
	return removed, observed
end

local function unified(date) return AppDirs.files.unified_prefix .. date .. AppDirs.files.extension end

local function errors(date) return AppDirs.files.errors_prefix .. date .. AppDirs.files.extension end

helpers.describe("logger purge", function()
	helpers.it("removes dated files older than the window, 14 days by default", function()
		local names = { ".", "..", unified("2026-03-01"), unified("2026-02-28"), errors("2026-03-01"),
			errors("2026-02-28"), unified("2026-03-15"), "x" .. unified("2020-01-01"), unified("2020-01-01") .. ".bak",
			(unified("2020-01-01"):gsub("%.", "_")) }
		local removed, lines = purge({ names = names })
		helpers.assert_eq(removed, { "/logs/" .. unified("2026-02-28"), "/logs/" .. errors("2026-02-28") })
		helpers.assert_eq(lines, { "[INFO] [logger] Old-log purge removed 2 stale file(s)." })
		helpers.assert_eq(purge({ names = names, days = 13 }), { "/logs/" .. unified("2026-03-01"),
			"/logs/" .. unified("2026-02-28"), "/logs/" .. errors("2026-03-01"), "/logs/" .. errors("2026-02-28") })
	end)

	helpers.it("writes nothing when nothing was stale", function()
		local removed, lines = purge({ names = { unified("2026-03-15"), "notes.txt" } })
		helpers.assert_eq({ removed, lines }, { {}, {} })
	end)

	helpers.it("removes retired files only when they are regular files", function()
		local topical = AppDirs.files.retired_topical_logs[1]
		local former = AppDirs.files.retired_prefixes[2] .. "2026-03-15" .. AppDirs.files.extension
		local names = { topical, former, "Other.log" }
		local asked = {}
		local removed, lines = purge({ names = names, lstat = function(path)
			asked[#asked + 1] = path
			return { mode = "file" }
		end })
		helpers.assert_eq(removed, { "/logs/" .. topical, "/logs/" .. former })
		helpers.assert_eq(asked, removed)
		helpers.assert_eq(lines, { "[INFO] [logger] Old-log purge removed 2 stale file(s)." })
		for _, lstat in ipairs({
			function() return { mode = "link" } end, function() return nil end, function() error("gone") end,
		}) do
			local kept, silent = purge({ names = names, lstat = lstat })
			helpers.assert_eq({ kept, silent }, { {}, {} })
		end
		helpers.assert_eq(purge({ names = names, lstat = false }), {})
	end)
end)

helpers.describe("logger purge refusals", function()
	helpers.it("reports each refused removal and counts only the confirmed ones", function()
		for _, case in ipairs({
			{ function() return nil, "Operation not permitted" end, "Operation not permitted" },
			{ function() error("raised", 0) end, "raised" },
			{ function() return nil end, "unknown error" },
			{ function() return nil, "" end, "unknown error" },
		}) do
			local topical = AppDirs.files.retired_topical_logs[1]
			local _, lines = purge({ names = { unified("2020-01-01"), topical }, remove = case[1] })
			helpers.assert_eq(lines, {
				"[WARNING] [logger] Cannot remove stale log \"/logs/" .. unified("2020-01-01") .. "\": " .. case[2] .. ".",
				"[WARNING] [logger] Cannot remove stale log \"/logs/" .. topical .. "\": " .. case[2] .. ".",
			})
		end
	end)

	helpers.it("purges what it listed before the walk failed", function()
		local removed, lines = purge({ names = { unified("2020-01-01") }, walk_error = "volume gone" })
		helpers.assert_eq(removed, { "/logs/" .. unified("2020-01-01") })
		helpers.assert_eq(lines, { "[WARNING] [logger] Log directory walk aborted for \"/logs/\": volume gone",
			"[INFO] [logger] Old-log purge removed 1 stale file(s)." })
	end)

	helpers.it("skips with a warning when the folder or the port cannot be read", function()
		for _, case in ipairs({
			{ function() error("cannot open", 0) end, "cannot open" }, { function() return nil end, "nil" },
		}) do
			local _, lines = purge({ dir = case[1] })
			helpers.assert_eq(lines, { "[WARNING] [logger] Cannot list \"/logs/\" — old-log purge skipped: " .. case[2] })
		end
		for _, fs in ipairs({ false, {} }) do
			with_logger({ fs = fs or nil }, function(logger, lines)
				logger._purge_old_logs("/logs/", 14)
				helpers.assert_eq(lines,
					{ "[WARNING] [logger] Filesystem port unavailable — old-log purge skipped." })
				logger._purge_old_logs("", 14)
				logger._purge_old_logs(nil, 14)
				helpers.assert_eq(#lines, 1, "no folder, nothing to say")
			end)
		end
	end)
end)

helpers.describe("logger purge age and names", function()
	helpers.it("ages by calendar day, across months, at any hour", function()
		with_logger({}, function(logger)
			for _, hour in ipairs({ 0, 12, 23 }) do
				local now = os.time({ year = 2026, month = 3, day = 1, hour = hour, min = 30 })
				for _, case in ipairs({
					{ "2026-02-28", 1, false }, { "2026-02-27", 1, true }, { "2026-03-01", 0, false },
					{ "2026-02-28", 0, true }, { "2025-12-31", 60, false }, { "2025-12-30", 60, true },
				}) do
					helpers.assert_eq(logger._dated_log_expired(case[1], now, case[2]), case[3],
						case[1] .. " " .. case[2] .. " at " .. hour)
				end
			end
		end)
	end)

	helpers.it("recognizes only a former app name's dated logs", function()
		with_logger({}, function(logger)
			for _, prefix in ipairs(AppDirs.files.retired_prefixes) do
				helpers.assert_eq(logger._retired_dated_name(prefix .. "2026-01-02" .. AppDirs.files.extension), true)
				helpers.assert_eq(logger._retired_dated_name(prefix .. "2026-01" .. AppDirs.files.extension), false)
				helpers.assert_eq(logger._retired_dated_name(prefix .. "2026-01-02" .. AppDirs.files.extension .. "x"), false)
			end
			helpers.assert_eq(logger._retired_dated_name(unified("2026-01-02")), false)
		end)
	end)
end)

return true
