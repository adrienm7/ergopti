--- tests/unit/core/logger/engine/sink/test_native_ownership.lua

--- ==============================================================================
--- MODULE: Logger Native Transport Ownership Tests
--- DESCRIPTION:
--- Once the native worker owns the log file, a line, an error window or a clean
--- quit exists only if this module hands it over and reports a refusal. These
--- cases replace the transport by a double of its contract and pin each value
--- the logger gives it, and what the logger does with every kind of answer.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNERS = {
	"core.logger.engine.logger", "core.logger.engine", "core.logger.adapters.log_transport", "hs", "tests.stubs.hs",
}

--- Loads the real logger over a transport double. An answer is the list of
--- values one call returns, or a function that may raise.
--- @param callback function Receives the logger, the fixture and the stamp-free lines.
local function with_logger(callback)
	helpers.with_stub_scope(OWNERS, function()
		local f = { calls = {}, options = nil, answers = {}, enqueued = {}, console = {}, files = {} }
		local function port(name, default)
			return function(...)
				f.calls[#f.calls + 1] = { name = name, ... }
				local answer = f.answers[name]
				if type(answer) == "function" then return answer(...) end
				if answer then return table.unpack(answer, 1, answer.n or #answer) end
				return default(...)
			end
		end
		f.transport = {
			start = port("start", function(options) f.options = options return true end),
			stop = port("stop", function() return true end),
			drain = port("drain", function() return true end),
			status = port("status", function() return { active = true, queued = 3 } end),
			enqueue = port("enqueue", function(line, variant)
				local record = { line = line, variant = variant }
				f.enqueued[#f.enqueued + 1] = record
				return record
			end),
		}
		package.loaded["core.logger.adapters.log_transport"] = f.transport
		local logger = helpers.load_with_stubs("core.logger.engine.logger", { fs = {}, timer = {} })
		local original_open, original_print = io.open, _G.print
		io.open = function(path, mode)
			local file = { path = path, mode = mode, writes = {}, flushes = 0, closed = false }
			function file:write(text) self.writes[#self.writes + 1] = text return self end
			function file:flush() self.flushes = self.flushes + 1 return self end
			function file:close()
				if f.close_answer then return f.close_answer() end
				self.closed = true
				return true
			end
			f.files[#f.files + 1] = file
			return file
		end
		_G.print = function(line) f.console[#f.console + 1] = line end
		--- Names of the calls made so far, except the reads of the status.
		function f.names()
			local out = {}
			for _, call in ipairs(f.calls) do if call.name ~= "status" then out[#out + 1] = call.name end end
			return out
		end
		--- Queued lines without their timestamp, with their variant.
		function f.lines()
			local out = {}
			for index, record in ipairs(f.enqueued) do out[index] = record.variant .. " " .. record.line:sub(25) end
			return out
		end
		local ok, err = xpcall(function()
			logger._purge_old_logs = function() end
			logger.set_level("DEBUG")
			callback(logger, f)
		end, debug.traceback)
		io.open, _G.print = original_open, original_print
		if not ok then error(err, 0) end
	end)
end

--- Starts with the native transport already committed.
local function with_native(callback)
	with_logger(function(logger, f)
		helpers.assert_eq({ logger.start_async_sink({ every = true }) }, { true })
		f.calls = {}
		callback(logger, f)
	end)
end

local STAMP = "2026-01-02 03:04:05:678 "

helpers.describe("logger native start", function()
	helpers.it("hands over the scheduler, the folder, the retention and a private formatter", function()
		with_logger(function(logger, f)
			local scheduler = { every = true }
			logger.init_log_path("/logs", 30)
			helpers.assert_eq({ logger.start_async_sink(scheduler) }, { true })
			helpers.assert_eq(f.options.scheduler == scheduler, true)
			helpers.assert_eq({ f.options.log_dir, f.options.retention_days }, { "/logs/", 30 })
			helpers.assert_eq(f.options.prepare_line(STAMP .. "[INFO] [menu] /Users/PrivateUser/x"),
				STAMP .. "[INFO] [menu] ~/x")
			helpers.assert_nil(f.options.port)
		end)
		with_logger(function(logger, f)
			logger.start_async_sink({})
			helpers.assert_eq({ f.options.log_dir, f.options.retention_days }, { logger.FALLBACK_LOG_DIR, 14 })
		end)
	end)

	helpers.it("forwards the seven native boundaries a test may replace, and nothing else", function()
		with_logger(function(logger, f)
			local overrides = {
				bootstrap_socket_factory = function() end, bootstrap_timeout_sec = 0.1, port = 4321, token = "t",
				getenv = function() end, clock = function() end, max_batch_records = 2,
			}
			logger.start_async_sink({}, overrides)
			for name, value in pairs(overrides) do helpers.assert_eq(f.options[name] == value, true, name) end
		end)
		with_logger(function(logger, f)
			logger.start_async_sink({}, { log_dir = "/elsewhere", on_delivered = 5 })
			helpers.assert_eq(f.options.log_dir, logger.FALLBACK_LOG_DIR)
			helpers.assert_eq(type(f.options.on_delivered), "function")
		end)
		with_logger(function(logger, f)
			helpers.assert_eq({ logger.start_async_sink({}, "port=1") },
				{ false, "transport_overrides must be a table when provided" })
			helpers.assert_eq(f.names(), {})
		end)
	end)

	helpers.it("commits once, and keeps writing the file itself after a refused start", function()
		with_native(function(logger, f)
			helpers.assert_eq({ logger.start_async_sink({}) }, { true })
			helpers.assert_eq(f.names(), {}, "a committed transport is not started again")
		end)
		for _, case in ipairs({
			{ { false, "no worker" }, "no worker" }, { { nil, "no answer" }, "no answer" }, { { 1 }, "1" },
			{ function() error("raised", 0) end, "raised" },
		}) do
			with_logger(function(logger, f)
				f.answers.start = case[1]
				helpers.assert_eq({ logger.start_async_sink({}) }, { false, case[2] })
				logger.info("t", "still local")
				helpers.assert_eq(f.enqueued, {})
				helpers.assert_eq(f.files[1].writes[2]:sub(25), "[INFO] [t] still local\n")
				f.answers.start = nil
				helpers.assert_eq({ logger.start_async_sink({}) }, { true })
				helpers.assert_eq(f.files[1].closed, true, "one owner of the file at a time")
			end)
		end
	end)
end)

helpers.describe("logger native file handover", function()
	helpers.it("refuses to share the file with the worker when it cannot be closed", function()
		for _, case in ipairs({
			{ function() return nil, "disk full" end, "disk full" },
			{ function() error("raised", 0) end, "raised" },
			{ function() return nil end, "nil" },
		}) do
			with_logger(function(logger, f)
				logger.info("t", "opened")
				f.close_answer = case[1]
				helpers.assert_eq({ logger.start_async_sink({}) },
					{ false, "unified boot log handle refused close: " .. case[2] })
				helpers.assert_eq(f.names(), {})
			end)
		end
	end)

	helpers.it("reopens the file and counts DEBUG lines afresh after the transport stopped", function()
		with_logger(function(logger, f)
			for index = 1, 39 do logger.debug("t", "before " .. index) end
			helpers.assert_eq(f.files[1].flushes, 1, "only the session marker was flushed")
			logger.start_async_sink({})
			helpers.assert_eq(logger.stop_async_sink(), true)
			logger.debug("t", "after")
			helpers.assert_eq(#f.files, 2)
			helpers.assert_eq({ #f.files[2].writes, f.files[2].flushes }, { 2, 1 })
		end)
	end)
end)

helpers.describe("logger native queue", function()
	helpers.it("queues the raw line and touches neither the file nor the console", function()
		with_native(function(logger, f)
			local seen = {}
			logger.set_sink(function(line, variant) seen[#seen + 1] = variant .. " " .. line:sub(25) error("sink") end)
			logger.info("menu", "/Users/PrivateUser/x")
			logger.warn("menu", "careful")
			local expected = { "info [INFO] [menu] /Users/PrivateUser/x", "warn [WARNING] [menu] careful" }
			helpers.assert_eq(f.lines(), expected, "redaction runs later, off the event tap")
			helpers.assert_eq(seen, expected)
			helpers.assert_eq({ f.console, f.files }, { {}, {} })
			helpers.assert_nil(logger.async_sink_status().last_error)
		end)
	end)

	helpers.it("records a refused line as the transport's error, but not a shed one", function()
		for _, case in ipairs({
			{ { false, "shed" }, nil }, { { nil, "queue full" }, "queue full" },
			{ function() error("raised", 0) end, "raised" },
		}) do
			with_native(function(logger, f)
				f.answers.enqueue = case[1]
				logger.info("t", "x")
				helpers.assert_eq(logger.async_sink_status().last_error, case[2])
			end)
		end
	end)

	helpers.it("attaches the notification to the exact ERROR record only", function()
		with_native(function(logger, f)
			logger.warn("t", "before")
			logger.error("menu", "Cannot open %s", "x.toml")
			logger.error("menu", "Plain")
			logger.warn("t", "after")
			local notifications = {}
			for index, record in ipairs(f.enqueued) do notifications[index] = record.notification or false end
			helpers.assert_eq(notifications, {
				false, { module_name = "menu", message = "Cannot open x.toml", template = "Cannot open %s" },
				{ module_name = "menu", message = "Plain", template = "Plain" }, false,
			})
			logger.set_level(100)
			logger.error("menu", "filtered")
			helpers.assert_eq(#f.enqueued, 4)
		end)
	end)

	helpers.it("attaches the notification to the bounded copy of a refused ERROR", function()
		with_native(function(logger, f)
			local rejected = {}
			f.answers.enqueue = function() return nil, "queue full", rejected end
			logger.error("menu", "lost")
			helpers.assert_eq(rejected.notification, { module_name = "menu", message = "lost", template = "lost" })
			f.answers.enqueue = function() return nil, "queue full", "no record" end
			logger.error("menu", "lost too")
			helpers.assert_eq(logger.async_sink_status().last_error, "queue full")
			rejected.notification = nil
			f.answers.enqueue = function() return nil, "queue full", rejected end
			logger.warn("menu", "not an error")
			helpers.assert_nil(rejected.notification)
		end)
	end)

	helpers.it("reports a recovered stall as INFO unless lines were shed", function()
		with_native(function(logger, f)
			f.options.on_stall_recovered(1600, 0)
			f.options.on_stall_recovered(700, 1)
			helpers.assert_eq(f.lines(), {
				"info [INFO] [logger] Native logger stalled 1600 ms before acknowledging; "
					.. "0 DEBUG/TRACE/DONE line(s) were shed meanwhile.",
				"warn [WARNING] [logger] Native logger stalled 700 ms before acknowledging; "
					.. "1 DEBUG/TRACE/DONE line(s) were shed meanwhile.",
			})
		end)
	end)
end)

helpers.describe("logger native delivery", function()
	helpers.it("prints the delivered line, redacting one the worker never prepared", function()
		with_native(function(logger, f)
			local private = STAMP .. "[INFO] [t] /Users/PrivateUser/x"
			for _, deliver in ipairs({ f.options.on_delivered, f.options.on_rejected }) do
				helpers.assert_eq({ deliver({ line = private }) }, { true })
				helpers.assert_eq({ deliver({ line = private, rejected = true, notification = "no table" }) }, { true })
			end
			helpers.assert_eq(f.console, { private, STAMP .. "[INFO] [t] ~/x", private, STAMP .. "[INFO] [t] ~/x" })
			helpers.assert_eq({ f.options.on_delivered(nil) }, { false, "asynchronous log record is malformed" })
			helpers.assert_eq({ f.options.on_delivered({ line = 5 }) }, { false, "asynchronous log record is malformed" })
		end)
	end)

	helpers.it("shows the error window and reports one that was not shown", function()
		with_native(function(logger, f)
			local record = { line = "x", notification = { module_name = "menu", message = "m x", template = "m %s" } }
			helpers.assert_eq({ f.options.on_delivered(record) }, { true }, "no handler is registered yet")
			local shown, answer = {}, nil
			logger.set_error_notification_handler(function(...) shown[#shown + 1] = { ... } return answer() end)
			answer = function() return true end
			helpers.assert_eq({ f.options.on_delivered(record) }, { true })
			helpers.assert_eq(shown, { { "menu", "m x", "m %s" } })
			for _, case in ipairs({
				{ function() return false, "no window" end, "no window" }, { function() return false end, "false" },
				{ function() return nil end, "nil" }, { function() return 1 end, "1" },
			}) do
				answer = case[1]
				helpers.assert_eq({ f.options.on_delivered(record) },
					{ false, "error notification delivery failed: " .. case[2] })
			end
			answer = function() error("window raised", 0) end
			local delivered, detail = f.options.on_delivered(record)
			helpers.assert_eq({ delivered, detail:match("^[^\n]*") },
				{ false, "error notification delivery failed: window raised" })
		end)
	end)
end)

helpers.describe("logger native failure", function()
	helpers.it("keeps the first undelivered failure and the latest one until a handler takes it", function()
		with_native(function(logger, f)
			f.options.on_failed("first")
			f.options.on_failed("second")
			local status = logger.async_sink_status()
			helpers.assert_eq({ status.pending_failure, status.last_error, status.queued }, { "first", "second", 3 })
			local received = {}
			helpers.assert_eq({ logger.set_async_sink_failure_handler("not callable") },
				{ false, "async sink failure handler must be a function" })
			helpers.assert_eq({ logger.set_async_sink_failure_handler(function(detail)
				received[#received + 1] = detail
			end) }, { true })
			helpers.assert_eq(received, { "first" })
			helpers.assert_nil(logger.async_sink_status().pending_failure)
			f.options.on_failed("third")
			f.options.on_failed(nil)
			f.options.on_failed(setmetatable({}, { __tostring = function() error("no text") end }))
			helpers.assert_eq(received, { "first", "third", "unknown asynchronous logger transport failure",
				"unprintable asynchronous logger failure" })
		end)
	end)

	helpers.it("retains the failure while its handler raises, and clears it once it is taken", function()
		with_native(function(logger, f)
			helpers.assert_eq(logger.set_async_sink_failure_handler(function() error("handler raised", 0) end), true)
			f.options.on_failed("first")
			f.options.on_failed("second")
			local status = logger.async_sink_status()
			helpers.assert_eq({ status.pending_failure, status.last_error }, { "first", "second" })
			helpers.assert_eq(status.failure_handler_error:match("^[^\n]*"), "handler raised")
			local taken, detail = logger.set_async_sink_failure_handler(function() error("again", 0) end)
			helpers.assert_eq({ taken, detail:match("^[^\n]*") }, { false, "again" })
			helpers.assert_eq(logger.async_sink_status().failure_handler_error, detail)
			local received = {}
			helpers.assert_eq({ logger.set_async_sink_failure_handler(function(failure)
				received[#received + 1] = failure
			end) }, { true })
			status = logger.async_sink_status()
			helpers.assert_eq(received, { "first" })
			helpers.assert_eq({ status.pending_failure, status.failure_handler_error }, {})
		end)
	end)

	-- The fail-safe itself may install its successor and meet a new failure: the
	-- outer delivery must not mark that newer failure as taken.
	helpers.it("does not take a newer failure for the one it just delivered", function()
		for _, registered_first in ipairs({ true, false }) do
			with_native(function(logger, f)
				local function successor(failure) if failure == "second" then error("not taken", 0) end end
				local function outer()
					logger.set_async_sink_failure_handler(successor)
					f.options.on_failed("second")
				end
				if registered_first then logger.set_async_sink_failure_handler(outer) end
				f.options.on_failed("first")
				if not registered_first then
					helpers.assert_eq({ logger.set_async_sink_failure_handler(outer) }, { true })
				end
				helpers.assert_eq(logger.async_sink_status().pending_failure, "second")
			end)
		end
	end)
end)

helpers.describe("logger native status and stop", function()
	helpers.it("archives a retired session's failure without blaming its successor", function()
		with_native(function(logger, f)
			local retired = f.options
			helpers.assert_eq(logger.stop_async_sink(), true)
			helpers.assert_eq(logger.start_async_sink({}), true)
			helpers.assert_nil(logger.async_sink_status().retired_sink_failure)
			retired.on_failed("late failure")
			local status = logger.async_sink_status()
			helpers.assert_nil(status.last_error)
			helpers.assert_eq(status.retired_sink_failure,
				{ generation = 1, last_error = "late failure", pending_failure = "late failure" })
		end)
	end)

	helpers.it("answers with its own state when the transport has no status", function()
		with_native(function(logger, f)
			f.answers.status = function() error("dead", 0) end
			helpers.assert_eq(logger.async_sink_status(), { active = true, last_error = "dead" })
			f.answers.status = { "no table" }
			helpers.assert_eq(logger.async_sink_status(), { active = true, last_error = "no table" })
			f.options.on_failed("known")
			helpers.assert_eq(logger.async_sink_status(), { active = true, last_error = "known" })
			f.answers.status = function() return { last_error = "transport's own" } end
			helpers.assert_eq(logger.async_sink_status().last_error, "transport's own")
		end)
	end)

	helpers.it("stays owned until the transport confirms its stop", function()
		for _, case in ipairs({
			{ { false, "still queued" }, "still queued" }, { { 1 }, "1" },
			{ function() error("raised", 0) end, "raised" },
		}) do
			with_native(function(logger, f)
				f.answers.stop = case[1]
				helpers.assert_eq(logger.stop_async_sink(), false)
				helpers.assert_eq(logger.async_sink_status().last_error, case[2])
				logger.info("t", "still queued")
				helpers.assert_eq(#f.enqueued, 1)
				f.answers.stop = nil
				helpers.assert_eq(logger.stop_async_sink(), true)
				logger.info("t", "local again")
				helpers.assert_eq(#f.enqueued, 1)
			end)
		end
	end)
end)

helpers.describe("logger shutdown", function()
	helpers.it("completes at once without a transport, and reports a raising continuation", function()
		with_logger(function(logger, f)
			helpers.assert_eq({ logger.begin_async_sink_shutdown(nil) }, { false, "on_done callback is required" })
			local done = {}
			helpers.assert_eq({ logger.begin_async_sink_shutdown(function(...) done[#done + 1] = { ... } end) }, { true })
			helpers.assert_eq(done, { { true, "transport already inactive" } })
			local begun, detail = logger.begin_async_sink_shutdown(function() error("raised", 0) end)
			helpers.assert_eq({ begun, detail:match("^[^\n]*") }, { false, "inactive shutdown callback failed: raised" })
			helpers.assert_eq(logger.async_sink_status().last_error, detail)
			helpers.assert_eq(f.names(), {})
		end)
	end)

	helpers.it("closes the open streak, then drains for at most two seconds", function()
		with_native(function(logger, f)
			for _ = 1, 3 do logger.info("t", "same") end
			local done = {}
			helpers.assert_eq({ logger.begin_async_sink_shutdown(function(...) done[#done + 1] = { ... } end) }, { true })
			helpers.assert_eq(f.names(), { "enqueue", "enqueue", "drain" })
			helpers.assert_eq(f.lines()[2], "info [INFO] [logger] ↑ 2 identical lines suppressed")
			local drain = f.calls[#f.calls]
			helpers.assert_eq(drain[2], 2.0)
			helpers.assert_eq(done, {})
			drain[1](true)
			drain[1](false, "late")
			helpers.assert_eq(done, { { true } }, "one verdict per shutdown")
			helpers.assert_nil(logger.async_sink_status().last_error)
		end)
	end)

	helpers.it("passes on a failed drain and records it", function()
		for _, case in ipairs({ { { false, "timed out" }, "timed out" }, { { 1 }, "native log drain failed" } }) do
			with_native(function(logger, f)
				local done = nil
				logger.begin_async_sink_shutdown(function(...) done = { ... } end)
				f.calls[#f.calls][1](table.unpack(case[1]))
				helpers.assert_eq(done, { false, case[1][2] })
				helpers.assert_eq(logger.async_sink_status().last_error, case[2])
			end)
		end
	end)
end)

helpers.describe("logger shutdown failures", function()
	helpers.it("hands a raising continuation to the failure handler", function()
		with_native(function(logger, f)
			local received = {}
			logger.set_async_sink_failure_handler(function(detail) received[#received + 1] = detail:match("^[^\n]*") end)
			logger.begin_async_sink_shutdown(function() error("quit raised", 0) end)
			f.calls[#f.calls][1](true)
			helpers.assert_eq(received, { "shutdown callback failed: quit raised" })
		end)
	end)

	helpers.it("answers a drain that could not begin", function()
		for _, case in ipairs({
			{ { false, "already draining" }, "already draining" }, { { 1 }, "1" },
			{ function() error("raised", 0) end, "raised" },
		}) do
			with_native(function(logger, f)
				f.answers.drain = case[1]
				local begun, detail = logger.begin_async_sink_shutdown(function() error("must not run") end)
				helpers.assert_eq({ begun, detail:match("^[^\n]*") }, { false, case[2] })
			end)
		end
		with_native(function(logger, f)
			f.transport.drain = nil
			helpers.assert_eq({ logger.begin_async_sink_shutdown(function() end) },
				{ false, "log transport has no asynchronous shutdown capability" })
		end)
	end)

	helpers.it("archives a drain verdict that arrives after its session was replaced", function()
		with_native(function(logger, f)
			logger.begin_async_sink_shutdown(function() end)
			local complete = f.calls[#f.calls][1]
			logger.stop_async_sink()
			logger.start_async_sink({})
			complete(false, "late drain")
			local status = logger.async_sink_status()
			helpers.assert_nil(status.last_error)
			helpers.assert_eq(status.retired_sink_failure, { generation = 1, last_error = "late drain" })
		end)
	end)
end)

return true
