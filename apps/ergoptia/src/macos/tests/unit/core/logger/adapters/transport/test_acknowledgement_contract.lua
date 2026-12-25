--- tests/unit/core/logger/adapters/transport/test_acknowledgement_contract.lua

--- ==============================================================================
--- MODULE: Log Transport Acknowledgement Contract Tests
--- DESCRIPTION:
--- Which answers count as an acknowledgement, and how a refusal or a failing
--- callback is recorded without losing or repeating a line.
--- ==============================================================================

local helpers = require("tests.helpers")
local Driver = require("tests.support.core.logger.transport_driver")

local with_transport, tick, count = Driver.with_transport, Driver.tick, Driver.count

helpers.describe("log transport acknowledgements", function()
	helpers.it("accepts the three spellings of loopback and only the bound port", function()
		for _, case in ipairs({
			{ { host = "127.0.0.1", port = 49321 }, true }, { { host = "::1", port = 49321 }, true },
			{ { host = "::ffff:127.0.0.1", port = "49321" }, true }, { { host = "127.0.0.2", port = 49321 }, false },
			{ { host = "::2", port = 49321 }, false }, { { port = 49321 }, false }, { { host = "127.0.0.1" }, false },
			{ { host = "127.0.0.1", port = 49322 }, false },
		}) do
			with_transport(nil, function(context)
				context.transport.enqueue("x", "info")
				tick(context)
				context:ack(1, nil, case[1])
				helpers.assert_eq(context.transport.status().queued, case[2] and 0 or 1,
					tostring(case[1].host) .. ":" .. tostring(case[1].port))
			end)
		end
	end)

	helpers.it("ignores any answer that is not the exact acknowledgement", function()
		with_transport({ batch_records = 2 }, function(context)
			context.transport.enqueue("x", "info")
			context.transport.enqueue("y", "info")
			tick(context)
			for _, overrides in ipairs({
				{ ack = 1 }, { ack = 3 }, { ack = -2 }, { ack = 2.5 }, { ack = "two" }, { v = 2 }, { token = "other" },
				{ session = "other" }, { kind = "configure" },
			}) do
				context:ack(2, overrides)
			end
			for _, raw in ipairs({ "", "{", "5" }) do context:raw_ack(raw) end
			helpers.assert_eq(context.transport.status().queued, 2)
			local parse, decode = context.hs.socket.udp.parseAddress, context.hs.json.decode
			context.hs.socket.udp.parseAddress = function() error("address") end
			context:ack(2)
			context.hs.socket.udp.parseAddress = function() return nil end
			context:ack(2)
			context.hs.socket.udp.parseAddress = nil
			context:ack(2)
			context.hs.socket.udp.parseAddress = parse
			context.hs.json.decode = nil
			context:ack(2)
			context.hs.json.decode = decode
			helpers.assert_eq({ context.transport.status().queued, context.transport.status().last_error }, { 2 })
			context:ack(2, { ack = "2" })
			helpers.assert_eq(context.transport.status().queued, 0)
			context:ack(2)
			helpers.assert_eq(#context.state.delivered, 2, "a repeated acknowledgement delivers nothing twice")
		end)
	end)
end)

helpers.describe("log transport refusals and receivers", function()
	helpers.it("names a refusal and waits a whole interval before resending", function()
		for _, case in ipairs({
			{ { reason = "bad_token", expected = 7 }, "native logger NACK: bad_token (expected sequence 7)" },
			{ {}, "native logger NACK: native logger rejected the datagram" },
		}) do
			with_transport(nil, function(context)
				context.transport.enqueue("x", "info")
				tick(context)
				tick(context, 0.25)
				case[1].kind = "nack"
				context:ack(nil, case[1])
				helpers.assert_eq(context.transport.status().last_error, case[2])
				helpers.assert_eq(context.state.failures, {}, "reported from the pump, never from the socket")
				tick(context, 0.25)
				helpers.assert_eq({ context.state.failures, count(context) }, { { case[2] }, 1 })
				tick(context, 0.25)
				helpers.assert_eq({ count(context), context.transport.status().queued }, { 2, 1 })
				context:ack(1)
				context:ack(nil, case[1])
				helpers.assert_eq(context.transport.status().queued, 0, "a refusal with nothing in flight is only recorded")
			end)
		end
	end)

	helpers.it("records a delivery its receiver refused or raised, and goes on", function()
		for _, case in ipairs({
			{ function() return false, "no window" end, "no window" }, { function() return nil end, "nil" },
			{ function() return 1 end, "1" }, { function() error("raised", 0) end, "raised" },
		}) do
			with_transport({ batch_records = 2 }, function(context)
				local received = {}
				context.transport.stop()
				context.options.session = "second-session"
				context.options.on_delivered = function(record)
					received[#received + 1] = record.line
					if #received == 1 then return case[1]() end
					return true
				end
				local fixture_ack = { session = "second-session" }
				context:start()
				context.transport.enqueue("x", "info")
				context.transport.enqueue("y", "info")
				tick(context)
				context:ack(2, fixture_ack)
				helpers.assert_eq(received, { "x", "y" })
				helpers.assert_eq(context.transport.status().last_error:match("^[^\n]*"),
					"delivery callback failed: " .. case[2])
			end)
		end
	end)
end)

helpers.describe("log transport callback failures", function()
	helpers.it("reports a receive callback that raises", function()
		with_transport(nil, function(context)
			context.transport.enqueue("x", "info")
			tick(context)
			context:ack(1, nil, { host = setmetatable({}, { __tostring = function() error("host", 0) end }), port = 49321 })
			helpers.assert_eq(context.transport.status().last_error:match("^[^\n]*"), "UDP receive callback failed: host")
		end)
	end)

	helpers.it("reports each distinct failure once, and keeps its handler's own", function()
		with_transport(nil, function(context)
			local broken = setmetatable({}, { __tostring = function() error("no text") end })
			context:ack(nil, { kind = "nack", reason = "a" })
			tick(context)
			tick(context)
			context:ack(nil, { kind = "nack", reason = "b" })
			tick(context)
			helpers.assert_eq(context.state.failures, { "native logger NACK: a", "native logger NACK: b" })
			helpers.assert_nil(context.transport.status().failure_callback_error)
			context.transport.stop()
			context.options.on_failed = function() error(broken) end
			context.options.session = "second-session"
			context:start()
			context:ack(nil, { kind = "nack", reason = "c", session = "second-session" })
			tick(context)
			local reported = context.transport.status().failure_callback_error
			helpers.assert_eq(reported:match("^failure callback failed: ") ~= nil, true)
			context:ack(nil, { kind = "nack", reason = "c", session = "second-session" })
			helpers.assert_eq(context.transport.status().failure_callback_error, reported, "the same failure keeps it")
			context:ack(nil, { kind = "nack", reason = "d", session = "second-session" })
			helpers.assert_nil(context.transport.status().failure_callback_error, "a new failure starts afresh")
		end)
	end)
end)

return true
