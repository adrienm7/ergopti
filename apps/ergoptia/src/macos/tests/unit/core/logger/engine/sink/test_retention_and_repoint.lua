--- tests/unit/core/logger/engine/sink/test_retention_and_repoint.lua

--- ==============================================================================
--- MODULE: Logger Retention and Re-pointed Folder
--- DESCRIPTION:
--- What the purge takes for a daily log, the hour its limit is computed at, the
--- timers it leaves to the native worker, and the folder a line goes to after the
--- first file was refused.
---
--- WHY:
--- The purge deletes files. A name matched in its middle deletes a copy the user
--- kept, and a limit computed near midnight deletes a day too early when the clock
--- changes.
--- ==============================================================================

local helpers = require("tests.helpers")
local LOG_FILES = require("core.fs._generated.app_dirs").files

local LOGGER, TRANSPORT = "core.logger.engine.logger", "core.logger.adapters.log_transport"
local OWNERS = { LOGGER, "core.logger.engine", TRANSPORT, "hs", "tests.stubs.hs" }

--- Runs a body over the real logger, a silent console and a transport double.
--- @param native table The hs services the logger finds.
local function with_logger(native, body)
	helpers.with_stub_scope(OWNERS, function()
		local transport = { stop = function() return true end, status = function() return {} end }
		function transport.start(options) transport.options = options; return true end
		package.loaded[TRANSPORT] = transport
		local logger = helpers.load_with_stubs(LOGGER, native)
		local saved = { io.open, os.remove, os.time, _G.print }
		_G.print = function() end
		local ok, err = xpcall(body, debug.traceback, logger, transport)
		io.open, os.remove, os.time, _G.print = table.unpack(saved)
		if not ok then error(err, 0) end
	end)
end

helpers.describe("logger retention", function()
	helpers.it("deletes a dated file by its whole name only", function()
		local dated = "2020-01-02" .. LOG_FILES.extension
		local names = { LOG_FILES.errors_prefix .. dated }
		for _, prefix in ipairs({ LOG_FILES.errors_prefix, LOG_FILES.unified_prefix, LOG_FILES.retired_prefixes[1] }) do
			names[#names + 1] = "copy " .. prefix .. dated
			names[#names + 1] = prefix .. dated .. ".kept"
		end
		local fs = { symlinkAttributes = function() return { mode = "file" } end }
		function fs.dir() local index = 0; return function() index = index + 1; return names[index] end end
		with_logger({ fs = fs }, function(logger)
			local removed = {}
			os.remove = function(path) removed[#removed + 1] = path; return true end
			logger._purge_old_logs("/logs/", 14)
			helpers.assert_eq(removed, { "/logs/" .. names[1] })
		end)
	end)

	helpers.it("computes its limit at noon, whatever the hour and the season of now", function()
		with_logger({}, function(logger)
			local asked, time = nil, os.time
			local now = time({ year = 2026, month = 7, day = 20, hour = 0, min = 17, sec = 9 })
			os.time = function(fields) asked = fields; return time(fields) end
			helpers.assert_eq(logger._dated_log_expired("2026-07-05", now, 14), true)
			os.time = time
			helpers.assert_eq({ asked.hour, asked.min, asked.sec }, { 12, 0, 0 })
		end)
	end)
end)

helpers.describe("logger purge timers", function()
	helpers.it("leaves alone one that fired inside its constructor", function()
		local stops = 0
		local function fire(_, fn) fn(); return { stop = function() stops = stops + 1 end } end
		with_logger({ fs = {}, timer = { doAfter = fire } }, function(logger)
			logger._purge_old_logs = function() end
			logger.init_log_path("/logs")
			helpers.assert_eq({ logger.start_async_sink({}), stops }, { true, 0 })
		end)
	end)

	helpers.it("does not trust the stop of a handle that says nothing of its state", function()
		with_logger({ fs = {}, timer = { doAfter = function() return "handle" end } }, function(logger)
			logger.init_log_path("/logs")
			string.stop = function() return true end
			local ok, started, detail = pcall(logger.start_async_sink, {})
			string.stop = nil
			helpers.assert_eq({ ok, started, detail }, { true, false, "purge timer 1 refused exact stop: true" })
		end)
	end)
end)

helpers.describe("logger folder", function()
	helpers.it("is the new one after the first file was refused the same day", function()
		with_logger({ fs = {}, timer = { doAfter = function() return {} end } }, function(logger)
			local opened = {}
			local file = {}
			function file:write() return self end
			function file:flush() return nil, "full" end
			function file:close() return true end
			io.open = function(path) opened[#opened + 1] = path:match("^/[^/]*/"); return file end
			logger.init_log_path("/first")
			logger.warn("module", "one")
			file.flush = function() return file end
			logger.warn("module", "two")
			file.flush = function() return nil, "full" end
			logger.warn("module", "three")
			opened = {}
			logger.init_log_path("/second")
			logger.warn("module", "four")
			helpers.assert_eq(opened, { "/second/", "/second/" })
		end)
	end)
end)

helpers.describe("logger failure of a replaced session", function()
	helpers.it("is archived under generation 0 when no session had started", function()
		with_logger({}, function(logger)
			io.open = function() return nil, "no file" end
			logger.set_error_notification_handler(function() return false, "no window" end)
			logger.error("module", "early")
			logger.start_async_sink({})
			helpers.assert_eq(logger.async_sink_status().retired_sink_failure.generation, 0)
		end)
	end)

	helpers.it("is archived with what its handler last did", function()
		with_logger({}, function(logger, transport)
			local refuse = true
			logger.set_async_sink_failure_handler(function() if refuse then error("no window", 0) end end)
			logger.start_async_sink({})
			local first = transport.options
			logger.stop_async_sink()
			logger.start_async_sink({})
			first.on_failed("late")
			local retired = logger.async_sink_status().retired_sink_failure
			helpers.assert_contains(retired.failure_handler_error, "no window")
			refuse = false
			first.on_failed("later")
			retired = logger.async_sink_status().retired_sink_failure
			helpers.assert_eq({ retired.last_error, retired.failure_handler_error }, { "later", nil })
			helpers.assert_eq(retired.failure_handler_error, nil)
		end)
	end)
end)

return true
