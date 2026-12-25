--- tests/unit/core/logger/adapters/transport/test_start_options.lua

--- ==============================================================================
--- MODULE: Log Transport Start Option Tests
--- DESCRIPTION:
--- A refused start aborts the boot and its text is what the user and the support
--- report read. Each option is pinned at its bounds.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.log_transport_fixture")
local Driver = require("tests.support.core.logger.transport_driver")

local each = Driver.each

local BATCH_LIMIT = "max_batch_records must be an integer between 1 and 64"

--- Asserts that a start is refused for one exact reason before any socket.
local function assert_refused_early(context, reason)
	helpers.assert_eq({ context:start() }, { false, reason })
	helpers.assert_eq({ context.state.bootstrap_new_calls, context.state.new_calls, context.state.every_calls },
		{ 0, 0, 0 }, reason)
	helpers.assert_eq(context.transport.status().active, false)
end

helpers.describe("log transport option validation", function()
	helpers.it("refuses each malformed option with its own reason", function()
		local port, token = "ERGOPTI_LOG_PORT is missing or invalid", "ERGOPTI_LOG_TOKEN is missing or too short"
		local dir = "log_dir must be a non-empty string"
		local scheduler = "TimerScheduler every/cancel capability is unavailable"
		each({
			{ "port", 0, port }, { "port", 65536, port }, { "port", 80.5, port }, { "port", "http", port },
			{ "token", string.rep("t", 31), token }, { "token", 5, token },
			{ "log_dir", "", dir }, { "log_dir", 5, dir }, { "log_dir", nil, dir },
			{ "scheduler", nil, scheduler }, { "scheduler", { every = print }, scheduler },
			{ "scheduler", { cancel = print }, scheduler },
			{ "scheduler", { every = print, cancel = 5 }, scheduler },
			{ "max_batch_records", 0, BATCH_LIMIT }, { "max_batch_records", 65, BATCH_LIMIT },
			{ "max_batch_records", 1.5, BATCH_LIMIT },
			{ "prepare_line", "text", "prepare_line must be a function" },
		}, function(context, case)
			context.options[case[1]] = case[2]
			assert_refused_early(context, case[3])
		end)
		each({ {} }, function(context)
			helpers.assert_eq({ context.transport.start("options") }, { false, "options must be a table" })
			helpers.assert_eq({ context.transport.start(nil) }, { false, "options must be a table" })
		end)
	end)

	helpers.it("accepts the options at their bounds", function()
		each({
			{ "port", 1, 1 }, { "port", 65535, 65535 }, { "port", "49321", 49321 }, { "max_batch_records", 1 },
			{ "max_batch_records", 64 }, { "max_batch_records", nil },
		}, function(context, case)
			context.options[case[1]] = case[2]
			context.state.preflight_address = { host = "127.0.0.1", port = case[3] or 49321 }
			helpers.assert_eq({ context:start() }, { true })
			helpers.assert_eq(context.state.sends[1].port, case[3] or 49321)
		end)
		each({ {} }, function(context)
			context.options.token = string.rep("t", 32)
			local started, detail = context:start()
			helpers.assert_eq({ started, detail }, { false, "bootstrap configure was refused: invalid authenticated ACK" },
				"32 bytes are enough, but the answer was signed with another token")
		end)
	end)

	helpers.it("reads the port and the token of the launcher's environment", function()
		local environment = { ERGOPTI_LOG_PORT = "49321", ERGOPTI_LOG_TOKEN = Fixture.TOKEN }
		each({ { injected = true }, { injected = false } }, function(context, case)
			context.options.port, context.options.token = nil, nil
			local original = os.getenv
			local function getenv(name) return environment[name] end
			if case.injected then context.options.getenv = getenv else os.getenv = getenv end
			local ok, started, detail = pcall(context.start, context)
			os.getenv = original
			helpers.assert_eq({ ok, started, detail }, { true, true })
		end)
	end)
end)

helpers.describe("log transport native capabilities", function()
	helpers.it("needs each native capability it will use", function()
		local json, udp = "hs.json encode/decode capability is unavailable", "hs.socket.udp is unavailable"
		local settings = "hs.settings cannot persist logger transport session"
		each({
			{ json, function(hs) hs.json = nil end }, { json, function(hs) hs.json = { encode = print } end },
			{ json, function(hs) hs.json = { decode = print } end },
			{ udp, function(hs) hs.socket = nil end }, { udp, function(hs) hs.socket = {} end },
			{ udp, function(hs) hs.socket = { udp = { new = print } } end },
			{ udp, function(hs) hs.socket = { udp = { parseAddress = print } } end },
			{ settings, function(hs) hs.settings = nil end },
			{ settings, function(hs) hs.settings = { set = print, clear = print } end },
			{ settings, function(hs) hs.settings = { get = print, clear = print } end },
			{ settings, function(hs) hs.settings = { get = print, set = print } end },
		}, function(context, case)
			case[2](context.hs)
			assert_refused_early(context, case[1])
		end)
	end)

	helpers.it("measures time on the injected clock, else on the scheduler's", function()
		each({
			{ "options" }, { "now_ns" }, { "now" },
			{ "none", "TimerScheduler monotonic clock capability is unavailable" },
		}, function(context, case)
			local reads = {}
			local function source(name, scale)
				return function() reads[name] = true return context.state.clock * scale end
			end
			context.options.clock = case[1] == "options" and source("options", 1) or nil
			context.scheduler.now_ns = case[1] ~= "now" and case[1] ~= "none" and source("now_ns", 1000000000) or nil
			context.scheduler.now = case[1] ~= "none" and source("now", 1) or nil
			if case[2] then return assert_refused_early(context, case[2]) end
			helpers.assert_eq({ context:start() }, { true })
			local settled = nil
			context.transport.enqueue("line", "info")
			context.transport.drain(function(...) settled = { ... } end, 1)
			context.state.clock = 100.99
			context.state.pump()
			helpers.assert_nil(settled)
			context.state.clock = 101
			context.state.pump()
			helpers.assert_eq(settled, { false, "native logger drain timed out with retained records" })
			helpers.assert_eq(reads, { [case[1]] = true })
		end)
	end)
end)

return true
