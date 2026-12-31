--- tests/unit/core/logger/engine/sink/test_sink_operations.lua

--- ==============================================================================
--- MODULE: Logger Synchronous Sink Operation Tests
--- DESCRIPTION:
--- Until the native worker owns the file, this sink is the only trace of a boot
--- that failed. These cases pin every file operation it performs, in order, and
--- what happens after each one is refused: the handle is closed, the loss is
--- printed once per episode, and the next line opens the file again.
--- ==============================================================================

local helpers = require("tests.helpers")
local AppDirs = require("core.fs._generated.app_dirs")

local OWNERS = {
	"core.logger.engine.logger", "core.logger.engine", "core.logger.adapters.log_transport", "socket", "hs",
	"tests.stubs.hs",
}
-- The session marker still spells the former app name.
local MARKER_NAME = AppDirs.files.retired_prefixes[2]:gsub("_$", "")
local NOW = 1700000000.25
local DAY = 86400
local DIR = "/virtual/logs/"

--- Runs the real logger over virtual files, clock and console.
--- @param callback function Receives the logger and the fixture.
local function with_logger(callback)
	helpers.with_stub_scope(OWNERS, function()
		local original = { open = io.open, date = os.date, time = os.time, print = _G.print }
		local f = { now = NOW, ops = {}, console = {}, purges = {}, refuse = {} }
		package.loaded["socket"] = { gettime = function() return f.now end }
		local logger = helpers.load_with_stubs("core.logger.engine.logger", { fs = {
			mkdir = function() return true end,
		}, timer = {
			doAfter = function(delay)
				f.purges[#f.purges + 1] = delay
				return { stop = function() return true end }
			end,
		} })
		function f.day(offset) return original.date("%Y-%m-%d", math.floor(f.now) + (offset or 0) * DAY) end
		function f.unified(dir) return (dir or DIR) .. AppDirs.files.unified_prefix .. f.day() .. AppDirs.files.extension end
		function f.errors(dir) return (dir or DIR) .. AppDirs.files.errors_prefix .. f.day() .. AppDirs.files.extension end
		function f.stamp() return original.date("%Y-%m-%d %H:%M:%S", math.floor(f.now)) .. ":250" end
		function f.marker() return "write \n===== " .. f.stamp() .. " — " .. MARKER_NAME .. " session opened =====\n" end
		function f.line(text) return "write " .. f.stamp() .. " " .. text .. "\n" end
		--- Takes the operations recorded on one path so far.
		function f.taken(path)
			local out, kept = {}, {}
			for _, operation in ipairs(f.ops) do
				local target = operation.path == path and out or kept
				target[#target + 1] = target == out and operation.text or operation
			end
			f.ops = kept
			return out
		end
		-- A refusal answers like a real file: nil plus a message, or a raise.
		local function perform(path, name, text, accepted)
			f.ops[#f.ops + 1] = { path = path, text = text }
			local refusal = f.refuse[name]
			if refusal == nil or (refusal.path ~= nil and refusal.path ~= path) then return accepted end
			if refusal.raise then error(refusal.raise, 0) end
			return nil, refusal.message
		end
		local ok, err = xpcall(function()
			io.open = function(path, mode)
				local file = {}
				function file:write(text) return perform(path, "write", "write " .. text, self) end
				function file:flush() return perform(path, "flush", "flush", self) end
				function file:close() return perform(path, "close", "close", true) end
				return perform(path, "open", "open " .. tostring(mode), file)
			end
			os.date = function(format, when) return original.date(format, when or math.floor(f.now)) end
			os.time = function(when) return when and original.time(when) or math.floor(f.now) end
			_G.print = function(line)
				if f.console_error then error("console closed") end
				f.console[#f.console + 1] = line
			end
			logger.set_level("DEBUG")
			callback(logger, f)
		end, debug.traceback)
		io.open, os.date, os.time, _G.print = original.open, original.date, original.time, original.print
		if not ok then error(err, 0) end
	end)
end

--- Starts in the virtual folder with the session marker already written.
local function with_open_log(callback)
	with_logger(function(logger, f)
		logger.init_log_path(DIR)
		logger.info("t", "first")
		f.taken(f.unified())
		f.console = {}
		callback(logger, f)
	end)
end

helpers.describe("logger synchronous sink", function()
	helpers.it("opens the day's file once, marks the session, and flushes each INFO line", function()
		with_logger(function(logger, f)
			logger.init_log_path(DIR)
			helpers.assert_eq(f.ops, {}, "choosing a folder opens nothing")
			logger.info("t", "one")
			logger.start("t", "two")
			helpers.assert_eq(f.taken(f.unified()), {
				"open a", f.marker(), "flush", f.line("[INFO] [t] one"), "flush", f.line("[START] [t] two"), "flush",
			})
			helpers.assert_eq(f.ops, {}, "INFO reaches no other file")
			helpers.assert_eq(f.console, { f.stamp() .. " [INFO] [t] one", f.stamp() .. " [START] [t] two" })
		end)
	end)

	helpers.it("writes to the default folder before a folder is chosen", function()
		with_logger(function(logger, f)
			logger.warn("t", "early")
			helpers.assert_eq(f.taken(f.unified(logger.FALLBACK_LOG_DIR)),
				{ "open a", f.marker(), "flush", f.line("[WARNING] [t] early"), "flush" })
			helpers.assert_eq(f.taken(f.errors(logger.FALLBACK_LOG_DIR)),
				{ "open a", f.line("[WARNING] [t] early"), "close" })
			helpers.assert_eq(logger.FALLBACK_BOOT_LOG_FILE, logger.FALLBACK_LOG_DIR .. AppDirs.macos.boot_journal)
		end)
	end)

	helpers.it("copies WARNING and ERROR to the errors file, opened and closed per line", function()
		with_open_log(function(logger, f)
			logger.warn("t", "careful")
			logger.error("t", "broken")
			helpers.assert_eq(f.taken(f.errors()), {
				"open a", f.line("[WARNING] [t] careful"), "close", "open a", f.line("[ERROR] [t] broken"), "close",
			})
		end)
	end)

	helpers.it("flushes DEBUG lines at every fortieth one, counted from the last flush", function()
		with_open_log(function(logger, f)
			local function debug_lines(from, to)
				for index = from, to do logger.debug("t", "line " .. index) end
				local flushes = 0
				for _, operation in ipairs(f.taken(f.unified())) do
					if operation == "flush" then flushes = flushes + 1 end
				end
				return flushes
			end
			helpers.assert_eq(debug_lines(1, 39), 0)
			helpers.assert_eq(debug_lines(40, 40), 1)
			helpers.assert_eq(debug_lines(41, 79), 0)
			helpers.assert_eq(debug_lines(80, 80), 1)
			helpers.assert_eq(debug_lines(81, 100), 0)
			logger.info("t", "important")
			helpers.assert_eq(f.taken(f.unified())[2], "flush", "an INFO line flushes the buffered ones")
			helpers.assert_eq(debug_lines(101, 139), 0)
			helpers.assert_eq(debug_lines(140, 140), 1)
		end)
	end)
end)

helpers.describe("logger sink robustness and rollover", function()
	helpers.it("keeps writing when the console or the test sink raises", function()
		with_open_log(function(logger, f)
			local seen = {}
			logger.set_sink(function(line, variant) seen[#seen + 1] = variant .. " " .. line error("sink") end)
			f.console_error = true
			logger.info("t", "kept")
			helpers.assert_eq(seen, { "info " .. f.stamp() .. " [INFO] [t] kept" })
			helpers.assert_eq(f.taken(f.unified()), { f.line("[INFO] [t] kept"), "flush" })
		end)
	end)

	helpers.it("closes the file of the old folder and opens the new one", function()
		with_open_log(function(logger, f)
			local old = f.unified()
			logger.init_log_path("/virtual/other")
			helpers.assert_eq(f.taken(old), { "close" })
			logger.warn("t", "moved")
			helpers.assert_eq(f.taken(old), {})
			helpers.assert_eq(f.taken(f.unified("/virtual/other/")),
				{ "open a", f.marker(), "flush", f.line("[WARNING] [t] moved"), "flush" })
			helpers.assert_eq(f.taken(f.errors("/virtual/other/")),
				{ "open a", f.line("[WARNING] [t] moved"), "close" })
		end)
	end)

	helpers.it("logs a midnight purge that no timer can carry, instead of purging on the write path", function()
		with_logger(function(logger, f)
			local purged, seen = 0, {}
			logger._purge_old_logs = function() purged = purged + 1 end
			logger.init_log_path(DIR)
			logger.info("t", "today")
			_G.hs.timer = nil
			f.now = NOW + DAY
			logger.set_sink(function(line) seen[#seen + 1] = line:sub(25) end)
			logger.info("t", "tomorrow")
			helpers.assert_eq(purged, 0)
			table.sort(seen)
			helpers.assert_eq(seen, { "[ERROR] [logger] Old-log purge was not scheduled for \"" .. DIR
				.. "\" — timer service unavailable.", "[INFO] [t] tomorrow" })
		end)
	end)

	helpers.it("rolls over at midnight, purging again only in a chosen folder", function()
		for _, chosen in ipairs({ true, false }) do
			with_logger(function(logger, f)
				local dir = chosen and DIR or logger.FALLBACK_LOG_DIR
				if chosen then logger.init_log_path(DIR, 9) end
				logger.info("t", "today")
				logger.info("t", "today again")
				helpers.assert_eq(#f.purges, chosen and 1 or 0)
				local old = f.unified(dir)
				f.taken(old)
				f.now = NOW + DAY
				logger.warn("t", "tomorrow")
				helpers.assert_eq(f.taken(old), { "close" })
				helpers.assert_eq(f.taken(f.unified(dir)),
					{ "open a", f.marker(), "flush", f.line("[WARNING] [t] tomorrow"), "flush" })
				helpers.assert_eq(f.taken(f.errors(dir)), { "open a", f.line("[WARNING] [t] tomorrow"), "close" })
				helpers.assert_eq(f.purges, chosen and { 5.0, 5.0 } or {})
			end)
		end
	end)
end)

local function refused_text(detail) return "[logger] unified log write refused: " .. detail end

--- Returns the refusal lines printed so far, and clears the console.
local function refusals(f)
	local out = {}
	for _, line in ipairs(f.console) do
		if line:find("log write refused", 1, true) then out[#out + 1] = line end
	end
	f.console = {}
	return out
end

helpers.describe("logger refused unified log", function()
	for _, case in ipairs({
		{ "write", { "write", "close" } },
		{ "flush", { "write", "flush", "close" } },
	}) do
		local operation = case[1]
		helpers.it("retires the file when its " .. operation .. " is refused, once per episode", function()
			with_open_log(function(logger, f)
				local path = f.unified()
				for episode = 1, 2 do
					f.refuse[operation] = { path = path, message = "disk full" }
					logger.info("t", "lost " .. episode)
					local performed = {}
					for index, text in ipairs(f.taken(path)) do performed[index] = text:match("^%a+") end
					helpers.assert_eq(performed, case[2])
					helpers.assert_eq(refusals(f), { refused_text("disk full") })
					logger.info("t", "still lost " .. episode)
					helpers.assert_eq(refusals(f), {}, "one line per episode")
					local retried = f.taken(path)
					helpers.assert_eq({ retried[1], retried[#retried] }, { "open a", "close" },
						"each later line tries the file again, and closes what it opened")
					f.refuse = {}
					logger.info("t", "kept " .. episode)
					helpers.assert_eq(f.taken(path), {
						"open a", f.marker(), "flush", f.line("[INFO] [t] kept " .. episode), "flush",
					})
				end
			end)
		end)
	end

	helpers.it("reports a raising write and a refusal without a message", function()
		with_open_log(function(logger, f)
			f.refuse.write = { path = f.unified(), raise = "stale handle" }
			logger.info("t", "lost")
			helpers.assert_eq(refusals(f), { refused_text("stale handle") })
			f.refuse = {}
			logger.info("t", "kept")
			f.refuse.write = { path = f.unified() }
			logger.info("t", "lost again")
			helpers.assert_eq(refusals(f), { refused_text("operation refused") })
		end)
	end)
end)

helpers.describe("logger unified log that cannot open", function()
	helpers.it("reports a refused open, with nil or a raise, and retries on the next line", function()
		for _, refusal in ipairs({ { message = "denied" }, { raise = "denied" } }) do
			with_logger(function(logger, f)
				logger.init_log_path(DIR)
				refusal.path = f.unified()
				f.refuse.open = refusal
				logger.warn("t", "lost")
				logger.info("t", "lost too")
				helpers.assert_eq(f.taken(f.unified()), { "open a", "open a" })
				helpers.assert_eq(refusals(f), { refused_text("denied") })
				helpers.assert_eq(f.taken(f.errors()), { "open a", f.line("[WARNING] [t] lost"), "close" },
					"the errors file still receives the warning")
			end)
		end
	end)

	helpers.it("does not write a line behind a refused session marker", function()
		for _, operation in ipairs({ "write", "flush" }) do
			with_logger(function(logger, f)
				logger.init_log_path(DIR)
				f.refuse[operation] = { path = f.unified(), message = "disk full" }
				logger.info("t", "lost")
				local performed = f.taken(f.unified())
				helpers.assert_eq(performed[#performed], "close")
				helpers.assert_eq(#performed, operation == "write" and 3 or 4)
				helpers.assert_eq(refusals(f), { refused_text("disk full") })
			end)
		end
	end)
end)

helpers.describe("logger refused errors file", function()
	helpers.it("names the first refusal and closes what it opened", function()
		for _, case in ipairs({
			{ "open", { message = "denied" }, { "open" }, "denied" },
			{ "open", { raise = "raised" }, { "open" }, "raised" },
			{ "write", { message = "disk full" }, { "open", "write", "close" }, "disk full" },
			{ "close", { message = "late full" }, { "open", "write", "close" }, "late full" },
			{ "close", {}, { "open", "write", "close" }, "operation refused" },
		}) do
			with_open_log(function(logger, f)
				case[2].path = f.errors()
				for episode = 1, 2 do
					f.refuse[case[1]] = case[2]
					logger.error("t", "lost " .. episode)
					logger.error("t", "lost again " .. episode)
					local performed = {}
					for index, text in ipairs(f.taken(f.errors())) do performed[index] = text:match("^%a+") end
					local twice = {}
					for _ = 1, 2 do for _, name in ipairs(case[3]) do twice[#twice + 1] = name end end
					helpers.assert_eq(performed, twice)
					local printed = {}
					for _, line in ipairs(f.console) do
						if line:find("refused: ", 1, true) then printed[#printed + 1] = line end
					end
					helpers.assert_eq(printed, { "[logger] errors-only log write refused: " .. case[4] })
					f.refuse, f.console = {}, {}
					logger.warn("t", "kept " .. episode)
					helpers.assert_eq(f.taken(f.errors()), { "open a", f.line("[WARNING] [t] kept " .. episode), "close" })
				end
			end)
		end
	end)
end)

return true
