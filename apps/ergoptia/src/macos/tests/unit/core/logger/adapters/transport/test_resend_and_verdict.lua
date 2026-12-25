--- tests/unit/core/logger/adapters/transport/test_resend_and_verdict.lua

--- ==============================================================================
--- MODULE: Log Transport Resend and Verdict Tests
--- DESCRIPTION:
--- The driver quits when this transport reports a dead worker, so the exact
--- moment of every resend, of the verdict and of a recovery report is pinned.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.log_transport_fixture")
local Driver = require("tests.support.core.logger.transport_driver")

local with_transport, tick, run_until, count = Driver.with_transport, Driver.tick, Driver.run_until, Driver.count

helpers.describe("log transport resends and stall verdict", function()
	helpers.it("resends after 0.5, 1, 2 then every 4 s, and gives up at exactly 30 s", function()
		with_transport(nil, function(context)
			context.transport.enqueue("x", "error")
			tick(context)
			local sent_at = { 0 }
			for step = 1, 119 do
				local before = count(context)
				tick(context, 0.25)
				if count(context) > before then sent_at[#sent_at + 1] = step * 0.25 end
			end
			helpers.assert_eq(sent_at, { 0, 0.5, 1.5, 3.5, 7.5, 11.5, 15.5, 19.5, 23.5, 27.5 })
			helpers.assert_eq(context.state.failures, {})
			helpers.assert_eq(context.transport.status().inflight_sends, 10)
			tick(context, 0.25)
			helpers.assert_eq(context.state.failures,
				{ "native logger did not ACK retained sequence 1 within the 30000 ms stall budget (10 sends)" })
			for _ = 1, 40 do tick(context, 0.25) end
			helpers.assert_eq(#context.state.failures, 1)
			for index = 3, #context.state.sends do
				helpers.assert_eq(context.state.sends[index], context.state.sends[2])
			end
		end)
	end)

	helpers.it("counts a parked run loop as four seconds, and a clock running backwards as none", function()
		with_transport(nil, function(context)
			context.transport.enqueue("x", "error")
			tick(context)
			tick(context, 1000)
			tick(context, -500)
			run_until(context, 500 + 25.75)
			helpers.assert_eq(context.state.failures, {})
			tick(context, 0.25)
			helpers.assert_eq(#context.state.failures, 1, "4 s parked and 26 s running are the whole budget")
		end)
	end)

	helpers.it("hands the verdict to the next tick once when the loop was frozen over half a second", function()
		for _, case in ipairs({ { 0.5, 1 }, { 0.75, 0 } }) do
			with_transport(nil, function(context)
				context.transport.enqueue("x", "error")
				tick(context)
				run_until(context, 29.5)
				tick(context, case[1])
				helpers.assert_eq(#context.state.failures, case[2], "a gap of " .. case[1] .. " s")
				tick(context, 0.75)
				helpers.assert_eq(#context.state.failures, 1, "the verdict is deferred once only")
			end)
		end
	end)
end)

helpers.describe("log transport refused send and recovery", function()
	helpers.it("retries a refused send without counting it, and reports the refusal", function()
		for _, mode in ipairs({ "nil", "false", "throw" }) do
			with_transport(nil, function(context)
				context.state.send_mode = mode
				context.transport.enqueue("x", "error")
				tick(context)
				helpers.assert_eq(#context.state.failures, 1)
				helpers.assert_eq(context.state.failures[1]:match("^UDP send was refused: ") ~= nil, true)
				if mode ~= "throw" then
					helpers.assert_eq(context.state.failures[1], "UDP send was refused: " .. mode)
				end
				helpers.assert_eq(context.transport.status().inflight_sends, 0)
				context.state.send_mode = nil
				tick(context, 0.25)
				helpers.assert_eq(count(context), 1)
				tick(context, 0.25)
				helpers.assert_eq({ count(context), context.transport.status().inflight_sends }, { 2, 1 })
			end)
		end
	end)

	helpers.it("reports the stall from the first send, once, and contains its observer", function()
		with_transport(nil, function(context)
			context.transport.enqueue("x", "error")
			tick(context)
			run_until(context, 1.75)
			context:ack(1)
			helpers.assert_eq(context.state.recoveries, {}, "never from the socket callback")
			tick(context)
			tick(context)
			helpers.assert_eq(context.state.recoveries, { { stalled_ms = 1750, shed = 0 } })
		end)
		for _, observer in ipairs({ false, function() error("observer", 0) end }) do
			Fixture.with_fixture(function()
				local context = Fixture.new_context({ batch_records = 1 })
				context.options.on_stall_recovered = observer or nil
				Fixture.configure(context)
				context.transport.enqueue("x", "error")
				tick(context)
				tick(context, 0.5)
				context:ack(1)
				tick(context)
				tick(context)
				helpers.assert_eq(#context.state.failures, observer and 1 or 0)
				if observer then
					helpers.assert_eq(context.state.failures[1]:match("^[^\n]*"), "stall recovery callback failed: observer")
				end
				helpers.assert_eq(context.transport.stop(), true)
			end)
		end
	end)
end)

return true
