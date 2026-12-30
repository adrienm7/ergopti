--- tests/unit/core/logger/adapters/transport/test_drain_and_stop.lua

--- ==============================================================================
--- MODULE: Log Transport Drain and Stop Tests
--- DESCRIPTION:
--- A clean quit is certified only when nothing is owned any more. These cases pin
--- each verdict, each deadline and each refused release.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.log_transport_fixture")
local Driver = require("tests.support.core.logger.transport_driver")

local with_transport, tick, run_until = Driver.with_transport, Driver.tick, Driver.run_until

helpers.describe("log transport drain", function()
	helpers.it("answers each refused drain", function()
		with_transport(nil, function(context)
			local transport = context.transport
			helpers.assert_eq({ transport.drain(nil, 1) }, { false, "drain callback must be a function" })
			for _, timeout in ipairs({ 0, -1, 2.25, "1", 0 / 0 }) do
				helpers.assert_eq({ transport.drain(function() end, timeout) },
					{ false, "logger drain timeout must be positive and bounded" })
			end
			helpers.assert_eq({ transport.drain(function() end) }, { true })
			helpers.assert_eq(transport.status().draining, true)
			helpers.assert_eq({ transport.drain(function() end) }, { false, "logger drain is already pending" })
			tick(context)
			helpers.assert_eq(transport.stop(), true)
			helpers.assert_eq({ transport.drain(function() end) }, { false, "asynchronous logger transport is inactive" })
		end)
	end)

	helpers.it("settles on the first tick that finds nothing owned, and fences producers", function()
		with_transport(nil, function(context)
			local settled = {}
			context.transport.enqueue("x", "info")
			context.transport.drain(function(...) settled[#settled + 1] = table.pack(...) end, 2)
			tick(context)
			helpers.assert_eq(type(context.transport.enqueue("late", "info")), "table", "lines are accepted meanwhile")
			context:ack(1)
			tick(context)
			context:ack(2)
			helpers.assert_eq(settled, {}, "never from the socket callback")
			tick(context)
			tick(context)
			helpers.assert_eq(#settled, 1)
			helpers.assert_eq({ settled[1][1], settled[1][2] }, { true })
			local status = context.transport.status()
			helpers.assert_eq({ status.active, status.accepting, status.draining }, { true, false, false })
			helpers.assert_nil(status.last_error)
			helpers.assert_eq({ context.transport.enqueue("x", "info") },
				{ nil, "asynchronous logger transport is not accepting" })
		end)
	end)

	helpers.it("times out at its deadline, two seconds by default, and stays usable", function()
		for _, case in ipairs({ { nil, 2 }, { 1.5, 1.5 } }) do
			with_transport(nil, function(context)
				local settled = nil
				context.transport.enqueue("x", "info")
				tick(context)
				context.transport.drain(function(...) settled = { ... } end, case[1])
				run_until(context, case[2] - 0.25)
				helpers.assert_nil(settled)
				tick(context, 0.25)
				helpers.assert_eq(settled, { false, "native logger drain timed out with retained records" })
				local status = context.transport.status()
				helpers.assert_eq({ status.accepting, status.draining, status.queued }, { true, false, 1 })
				helpers.assert_eq(status.last_error, "native logger drain timed out with retained records")
				context:ack(1)
				helpers.assert_eq(context.transport.drain(function(...) settled = { ... } end, 1), true)
				tick(context)
				helpers.assert_eq(settled, { true }, "the timeout does not spoil the next verdict")
			end)
		end
	end)
end)

helpers.describe("log transport drain verdict", function()
	helpers.it("does not certify a drain during which something failed", function()
		with_transport(nil, function(context)
			local settled = nil
			context:ack(nil, { kind = "nack", reason = "before" })
			context.transport.enqueue("x", "info")
			context.transport.drain(function(...) settled = { ... } end, 2)
			context:ack(nil, { kind = "nack", reason = "first" })
			context:ack(nil, { kind = "nack", reason = "second" })
			tick(context)
			context:ack(1)
			tick(context)
			helpers.assert_eq(settled, { false, "native logger NACK: first" })
			helpers.assert_eq(context.transport.status().accepting, true)
		end)
	end)

	helpers.it("waits for refused errors as well", function()
		with_transport({ batch_records = 64 }, function(context)
			for _ = 1, 8192 do context.transport.enqueue("x", "warn") end
			for _ = 1, 9 do context.transport.enqueue("lost", "error") end
			local settled = nil
			context.transport.drain(function(...) settled = { ... } end, 2)
			while context.transport.status().queued > 0 do
				local blocked = context.transport.status().rejected_error_fallback_queued
				tick(context)
				helpers.assert_eq(context.transport.status().rejected_error_fallback_queued, math.max(0, blocked - 8))
				context:ack(context.state.sends[#context.state.sends].tag)
			end
			helpers.assert_nil(settled)
			tick(context)
			helpers.assert_eq(settled, { true })
		end)
	end)

	helpers.it("contains a continuation that raises, on either verdict", function()
		for _, timed_out in ipairs({ true, false }) do
			with_transport(nil, function(context)
				if timed_out then context.transport.enqueue("x", "info") end
				context.transport.drain(function() error("quit raised", 0) end, 0.25)
				tick(context, 0.25)
				helpers.assert_eq(context.transport.status().last_error:match("^[^\n]*"),
					"drain callback failed: quit raised")
				helpers.assert_eq(context.transport.status().draining, false)
			end)
		end
	end)
end)

helpers.describe("log transport stop", function()
	helpers.it("refuses while anything is retained", function()
		local refusal = "logger stop refused while retained records or a drain remain"
		for _, retain in ipairs({
			function(context) context.transport.enqueue("x", "info") end,
			function(context) context.transport.enqueue("x", "info") tick(context) end,
			function(context) context.transport.drain(function() end, 1) end,
		}) do
			with_transport(nil, function(context)
				retain(context)
				helpers.assert_eq(context.transport.stop(), false)
				local status = context.transport.status()
				helpers.assert_eq({ status.last_error, status.active, status.accepting }, { refusal, true, true })
				helpers.assert_eq({ context.state.cancel_calls, context.state.close_calls }, { 0, 0 })
			end)
		end
	end)

	helpers.it("names the capability that refused its release, and retries it", function()
		for _, case in ipairs({
			{ "cancel_mode", "false", "logger pump timer refused cancellation", 0 },
			{ "cancel_mode", "throw", "logger pump timer refused cancellation", 0 },
			{ "close_mode", "false", "logger UDP socket refused close: false", 1 },
			{ "close_mode", "throw", "logger UDP socket refused close: ", 1 },
		}) do
			with_transport(nil, function(context)
				context.state[case[1]] = case[2]
				helpers.assert_eq(context.transport.stop(), false)
				local status = context.transport.status()
				helpers.assert_eq(status.last_error:sub(1, #case[3]), case[3])
				helpers.assert_eq({ status.active, status.accepting }, { true, false })
				helpers.assert_eq({ context.state.cancel_calls, context.state.close_calls }, { 1, case[4] })
				context.state[case[1]] = nil
				helpers.assert_eq(context.transport.stop(), true)
				helpers.assert_eq(context.state.cancel_calls, case[4] == 1 and 1 or 2,
					"a cancelled timer is not cancelled twice")
				status = context.transport.status()
				helpers.assert_eq({ status.active, status.accepting, status.configured }, { false, false, false })
			end)
		end
		with_transport(nil, function(context)
			local close = context.socket.close
			context.socket.close = nil
			helpers.assert_eq(context.transport.stop(), false)
			helpers.assert_eq(context.transport.status().last_error, "logger UDP socket has no close method")
			context.socket.close = function() return nil end
			helpers.assert_eq(context.transport.stop(), false)
			helpers.assert_eq(context.transport.status().last_error, "logger UDP socket refused close: nil")
			context.socket.close = close
			helpers.assert_eq(context.transport.stop(), true)
		end)
		with_transport(nil, function(context)
			local cancel = context.scheduler.cancel
			context.scheduler.cancel = nil
			helpers.assert_eq(context.transport.stop(), false)
			helpers.assert_eq(context.transport.status().last_error, "logger pump timer has no cancellation owner")
			context.scheduler.cancel = cancel
			helpers.assert_eq(context.transport.stop(), true)
		end)
	end)
end)

helpers.describe("log transport after a stop", function()
	helpers.it("archives the late failure of a session that had no failure handler", function()
		with_transport(nil, function(context)
			context.transport.stop()
			context.options.on_failed = nil
			context.options.session = "second-session"
			context:start()
			context.transport.drain(function()
				context.transport.stop()
				context.options.session = "third-session"
				context:start()
				error("late", 0)
			end, 1)
			tick(context)
			local status = context.transport.status()
			helpers.assert_nil(status.last_error)
			helpers.assert_eq(status.retired_failure.generation, 2)
			helpers.assert_eq(status.retired_failure.last_error:match("^[^\n]*"), "drain callback failed: late")
		end)
	end)

	helpers.it("is idempotent, and a stopped pump or socket does nothing", function()
		Fixture.with_fixture(function()
			helpers.assert_eq(Fixture.new_context().transport.stop(), true, "nothing was ever started")
		end)
		with_transport(nil, function(context)
			helpers.assert_eq({ context.transport.stop(), context.transport.stop() }, { true, true })
			helpers.assert_eq({ context.state.cancel_calls, context.state.close_calls }, { 1, 1 })
			tick(context)
			context:ack(nil, { kind = "nack", reason = "late" })
			helpers.assert_eq({ #context.state.sends, context.transport.status().last_error }, { 1 })
		end)
	end)

	helpers.it("forgets the stall of the session it closed", function()
		with_transport(nil, function(context)
			context.transport.enqueue("x", "debug")
			tick(context)
			tick(context, 0.5)
			context:ack(1)
			helpers.assert_eq(context.transport.stop(), true)
			context.options.session = "second-session"
			context:start()
			tick(context, 1000)
			helpers.assert_eq(context.state.recoveries, {}, "a pending recovery belongs to its own session")
			context.transport.enqueue("y", "error")
			tick(context)
			run_until(context, 1000.5 + 29.75)
			helpers.assert_eq(context.state.failures, {})
			tick(context, 0.25)
			helpers.assert_eq(#context.state.failures, 1)
		end)
	end)
end)

return true
