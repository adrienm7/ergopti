--- tests/unit/core/logger/adapters/transport/test_owed_reports.lua

--- ==============================================================================
--- MODULE: Log Transport Owed Reports
--- DESCRIPTION:
--- What the transport says of itself before it starts, when its clock fails, when
--- a callback of its owner raises, and to whom an earlier failure still belongs.
---
--- WHY:
--- The transport is the only witness of a lost log. A figure read before the start
--- that raises, or a failure reported from inside the callback that caused it,
--- breaks the health window at the moment it is needed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.log_transport_fixture")
local Driver = require("tests.support.core.logger.transport_driver")

local with_transport, tick = Driver.with_transport, Driver.tick

--- Raises an error object that cannot be turned into text.
local function raise_unprintable()
	error(setmetatable({}, { __tostring = function() error("no text", 0) end }))
end

helpers.describe("log transport: figures", function()
	helpers.it("are all zero before the first start", function()
		Fixture.with_fixture(function()
			local status = Fixture.new_context().transport.status()
			for _, name in ipairs({ "queued", "dropped_total", "dropped_noncritical", "dropped_critical",
				"rejected_error_fallback_queued", "rejected_error_fallback_overflow", "stall_shed",
				"stall_shed_total", "stalls_recovered" }) do
				helpers.assert_eq(status[name], 0, name)
			end
			helpers.assert_eq({ status.active, status.accepting }, { false, false })
		end)
	end)

	helpers.it("keep the failure of an earlier session, and only that one", function()
		with_transport(nil, function(context)
			local transport = context.transport
			context.state.cancel_mode = "false"
			helpers.assert_eq({ transport.stop(), transport.status().retired_failure }, { false, nil })
			helpers.assert_eq(transport.status().retired_failure, nil)
			context.state.cancel_mode = nil
			for session = 2, 3 do
				helpers.assert_eq(transport.stop(), true)
				context.options.session = "session-" .. session
				helpers.assert_eq(context:start(), true)
				helpers.assert_eq(transport.status().retired_failure.last_error, "logger pump timer refused cancellation")
			end
		end)
	end)
end)

helpers.describe("log transport: a clock that fails", function()
	helpers.it("is replaced by the wall clock, whatever it raises or answers", function()
		for _, broken in ipairs({ function() error(1e15) end, function() return "soon" end }) do
			with_transport(nil, function(context)
				-- The clock was fixed at the start, so it is broken through the state it reads.
				local drained = 0
				context.transport.stop()
				local read = os.time
				context.options.clock = function() return read() end
				context.options.session = "broken-clock"
				context:start()
				context.transport.enqueue("line", "info")
				context.transport.drain(function() drained = drained + 1 end)
				read = broken
				tick(context)
				local status = context.transport.status()
				helpers.assert_eq({ status.last_error, status.inflight_sequence, drained }, { nil, 1, 0 })
			end)
		end
	end)
end)

helpers.describe("log transport: a callback of its owner that raises", function()
	helpers.it("is reported even when its error has no text", function()
		with_transport(nil, function(context)
			context.transport.stop()
			context.options.session, context.options.on_ready = "unprintable", raise_unprintable
			helpers.assert_eq(context:start(), true)
			helpers.assert_eq(context.state.failures, { "ready callback failed: unprintable transport error" })
		end)
	end)

	helpers.it("is reported by the next tick, not from inside the drain that ran it", function()
		for _, queued in ipairs({ false, true }) do
			with_transport(nil, function(context)
				if queued then context.transport.enqueue("line", "info"); tick(context) end
				context.transport.drain(function() error("observer", 0) end, 1)
				tick(context, 1)
				helpers.assert_eq(context.state.failures, {})
				tick(context)
				helpers.assert_eq(#context.state.failures, 1)
				helpers.assert_eq(context.state.failures[1]:match("^[^\n]*"), "drain callback failed: observer")
			end)
		end
	end)

	helpers.it("is reported by the next tick, not from inside the socket callback", function()
		with_transport(nil, function(context)
			context.transport.enqueue("line", "info")
			tick(context)
			context:ack(1, nil, { host = setmetatable({}, { __tostring = function() error("host", 0) end }), port = 49321 })
			helpers.assert_eq(context.state.failures, {})
			tick(context)
			helpers.assert_eq(#context.state.failures, 1)
		end)
	end)
end)

helpers.describe("log transport: the pump of a session", function()
	helpers.it("closes the socket of its first exchange once, whatever follows", function()
		with_transport(nil, function(context)
			helpers.assert_eq({ context.transport.stop(), context.transport.stop() }, { true, true })
			helpers.assert_eq(context.state.bootstrap_close_calls, 1)
		end)
	end)

	helpers.it("settles nothing for the session that replaced it", function()
		with_transport(nil, function(context)
			local first = context.state.pump
			context.transport.stop()
			context.options.session = "second"
			context:start()
			local drained = 0
			context.transport.drain(function() drained = drained + 1 end)
			first()
			helpers.assert_eq(drained, 0)
			context.state.pump()
			helpers.assert_eq(drained, 1)
		end)
	end)

	helpers.it("reports at once what raised inside it", function()
		with_transport(nil, function(context)
			context.transport.enqueue("line", "info")
			context.hs.json = nil
			tick(context)
			helpers.assert_eq(#context.state.failures, 1)
			helpers.assert_contains(context.state.failures[1], "logger pump callback failed: ")
			helpers.assert_contains(context.state.failures[1], "json")
		end)
	end)
end)

helpers.describe("log transport: a start", function()
	helpers.it("needs no clock of the scheduler when it is given one", function()
		with_transport(nil, function(context)
			context.transport.stop()
			context.options.session = "own-clock"
			context.scheduler.now_ns = nil
			helpers.assert_eq({ context:start() }, { true })
		end)
	end)

	helpers.it("asks the worker nothing when its request cannot be written", function()
		with_transport(nil, function(context)
			context.transport.stop()
			context.options.session = "no-request"
			context.hs.json.encode = function() error("codec", 0) end
			local calls = context.state.bootstrap_new_calls
			helpers.assert_eq({ context:start() }, { false, "log datagram JSON encoding failed: codec" })
			helpers.assert_eq(context.state.bootstrap_new_calls, calls)
		end)
	end)
end)

helpers.describe("log transport: a drain", function()
	helpers.it("does not answer for the failure of the one before it", function()
		with_transport(nil, function(context)
			local answers = {}
			local function drain() context.transport.drain(function(settled) answers[#answers + 1] = settled end) end
			context.transport.enqueue("line", "info")
			tick(context)
			drain()
			context.state.delivered_mode = "false"
			context:ack(1)
			tick(context)
			drain()
			tick(context)
			helpers.assert_eq(answers, { false, true })
		end)
	end)
end)

return true
