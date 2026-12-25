--- tests/unit/core/logger/adapters/transport/test_start_runtime.lua

--- ==============================================================================
--- MODULE: Log Transport Runtime Socket Tests
--- DESCRIPTION:
--- A refused start aborts the boot and its text is what the user and the support
--- report read. Each acquired socket and timer is released or kept.
--- ==============================================================================

local helpers = require("tests.helpers")
local Driver = require("tests.support.core.logger.transport_driver")

local each = Driver.each

helpers.describe("log transport runtime socket", function()
	helpers.it("names the operation that failed and releases the socket it acquired", function()
		each({
			{ config = { construct_mode = "nil" }, detail = "UDP socket construction failed: nil", closes = 0 },
			{ config = { construct_mode = "false" }, detail = "UDP socket construction failed: false", closes = 0 },
			{ config = { construct_mode = "throw" }, detail = "UDP socket construction failed: ", closes = 0 },
			{ config = { no_listen = true }, detail = "UDP socket has no listen/receive method", closes = 1 },
			{ config = { no_receive = true }, detail = "UDP socket has no listen/receive method", closes = 1 },
			{ config = { listen_mode = "nil" }, detail = "UDP ephemeral bind failed: nil", closes = 1 },
			{ config = { listen_mode = "false" }, detail = "UDP ephemeral bind failed: false", closes = 1 },
			{ config = { listen_mode = "throw" }, detail = "UDP ephemeral bind failed: ", closes = 1 },
			{ config = { receive_mode = "nil" }, detail = "UDP receive activation failed: nil", closes = 1 },
			{ config = { receive_mode = "false" }, detail = "UDP receive activation failed: false", closes = 1 },
			{ config = { receive_mode = "throw" }, detail = "UDP receive activation failed: ", closes = 1 },
			{ config = { every_mode = "nil" }, detail = "logger pump timer failed to commit: nil", closes = 1 },
			{ config = { every_mode = "throw" }, detail = "logger pump timer failed to commit: ", closes = 1 },
			{ config = { every_mode = "refuse" }, detail = "logger pump timer failed to commit: table: ", closes = 1,
				cancels = 1 },
		}, function(context, case)
			local started, detail = context:start()
			helpers.assert_eq({ started, detail:sub(1, #case.detail) }, { false, case.detail })
			helpers.assert_eq({ context.state.close_calls, context.state.cancel_calls }, { case.closes, case.cancels or 0 })
			local status = context.transport.status()
			helpers.assert_eq({ status.active, status.accepting, status.configured }, { false, false, false })
		end)
	end)

	helpers.it("keeps a timer or a socket whose release was refused, and releases it before restarting", function()
		each({ { mode = "false" }, { mode = "throw" } }, function(context, case)
			local scheduler_every = context.scheduler.every
			context.scheduler.every = function(...) return (scheduler_every(...)), false end
			context.state.cancel_mode = case.mode
			helpers.assert_eq((context:start()), false)
			local handle = context.state.timer_handle
			helpers.assert_eq(context.state.close_calls, 0, "a socket its timer may still use stays open")
			context.state.cancel_mode = nil
			context.scheduler.every = scheduler_every
			context.options.session = "second-session"
			helpers.assert_eq({ context:start() }, { true })
			helpers.assert_eq(context.state.cancel_handles[2] == handle, true)
			helpers.assert_eq(context.state.close_calls, 1)
		end)
	end)

	helpers.it("announces readiness once, after it accepts lines", function()
		each({ {} }, function(context)
			local accepted = nil
			context.options.on_ready = function() accepted = context.transport.enqueue("early", "info") end
			helpers.assert_eq({ context:start() }, { true })
			helpers.assert_eq(type(accepted), "table")
			helpers.assert_eq({ context.state.failures, context.transport.status().last_error }, { {} })
			helpers.assert_eq({ context:start() }, { true }, "an accepting transport is already started")
			helpers.assert_eq({ context.state.bootstrap_new_calls, context.state.every_calls }, { 1, 1 })
		end)
		each({ {} }, function(context)
			context.options.on_ready = function() error("not ready", 0) end
			helpers.assert_eq({ context:start() }, { true })
			helpers.assert_eq(#context.state.failures, 1)
			helpers.assert_eq(context.state.failures[1]:match("^[^\n]*"), "ready callback failed: not ready")
		end)
	end)
end)

helpers.describe("log transport restart", function()
	helpers.it("refuses a restart while a drained session waits for its stop", function()
		each({ {} }, function(context)
			context:start()
			context.transport.drain(function() end, 1)
			context.state.pump()
			helpers.assert_eq({ context:start() }, { false, "logger transport is already draining" })
			helpers.assert_eq({ context.transport.stop() }, { true })
			context.options.session = "second-session"
			helpers.assert_eq({ context:start() }, { true })
		end)
	end)

	helpers.it("starts a session with no memory of the previous one", function()
		each({ { config = { batch_records = 64 } } }, function(context)
			context:start()
			for _ = 1, 7169 do context.transport.enqueue("x", "info") end
			context.transport.enqueue(string.rep("x", 65537), "error")
			while context.transport.status().queued > 0 do
				context.state.clock = context.state.clock + 0.01
				context.state.pump()
				context:ack(context.state.sends[#context.state.sends].tag)
			end
			helpers.assert_eq(context.transport.stop(), true)
			context.options.session = "second-session"
			context:start()
			helpers.assert_eq(context.transport.status(), {
				active = true, accepting = true, configured = true, delivery_active = false, queued = 0,
				max_record_bytes = 65536, dropped_total = 0, dropped_noncritical = 0, dropped_critical = 0,
				dropped_by_variant = {}, rejected_error_fallback_queued = 0, rejected_error_fallback_overflow = 0,
				stalled = false, stall_budget_sec = 30, stalled_sheddable_limit = 1024, stall_shed = 0,
				stall_shed_total = 0, stalls_recovered = 0, draining = false,
				retired_failure = { generation = 1,
					last_error = "asynchronous logger record exceeds the 65536 bytes admission ceiling" },
			})
			context.transport.enqueue("first", "info")
			context.state.pump()
			helpers.assert_eq(context.state.sends[#context.state.sends].tag, 1)
		end)
	end)
end)

return true
