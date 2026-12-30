--- tests/unit/platform/input/uinput_writer/test_transaction_dispatch.lua

--- ==============================================================================
--- MODULE: uinput Writer Transaction Dispatch
--- DESCRIPTION:
--- A dispatch lends one reserved write to the forwarding adapter. The adapter may
--- send that event once, nothing else, and its word alone never counts as an
--- acknowledgement.
--- ==============================================================================

local helpers = require("tests.helpers")
local Channel = require("tests.support.platform.uinput_writer_channel")

--- Opens a captured channel under a reservation, with a pointer device.
local function reserved()
	local session = Channel.new()
	local capability, keyboard = session.own()
	helpers.assert_eq(session.writer.emit_relative(0, 1), true)
	local token = session.writer.acquire_transaction(capability)
	helpers.assert_type(token, "table")
	return session, token, keyboard
end

helpers.describe("uinput_writer: a dispatched event", function()
	helpers.it("lends the adapter exactly the reserved event, once", function()
		local session, token, keyboard = reserved()
		local writer, received, attempts = session.writer, nil, nil
		local sent = writer.dispatch_transaction(token, function(...)
			received = { ... }
			attempts = { writer.emit(31, 1), writer.emit(30, 0), writer.emit(30, 1), writer.emit(30, 1) }
			return true
		end, 30, 1)
		helpers.assert_eq(sent, true)
		helpers.assert_eq(received, { 30, 1 })
		helpers.assert_eq(attempts, { false, false, true, false })
		helpers.assert_eq(Channel.trace(keyboard), "1:30:1")
		helpers.assert_eq(writer.transaction_view(token).down, { 30 })
		helpers.assert_eq(writer.emit(30, 0), false, "the loan ends with the dispatch")
	end)

	helpers.it("believes only an acknowledged event reported by its adapter", function()
		local answers = {
			{ "an adapter that sends nothing", function() return true end, "" },
			{ "an adapter that sends another event", function(writer) writer.emit(31, 1); return true end, "" },
			{ "an adapter that reports a failure", function(writer) writer.emit(30, 1); return false end, "1:30:1" },
			{ "an adapter that only answers a value", function(writer) writer.emit(30, 1); return 1 end, "1:30:1" },
			{ "an adapter that raises", function(writer) writer.emit(30, 1); error("adapter failed") end, "1:30:1" },
			{ "an adapter that ignores a refused write", function(writer, session)
				session.on("write", function() return false end)
				writer.emit(30, 1)
				return true
			end, "1:30:1!" },
			{ "an adapter that hides an emission that raised", function(writer)
				writer.transaction_emit = function() error("no emission") end
				pcall(writer.emit, 30, 1)
				return true
			end, "" },
			{ "an adapter that ends the reservation", function(writer, session, token)
				writer.emit(30, 1)
				helpers.assert_eq(writer.restore_transaction(token), true)
				helpers.assert_eq(writer.release_transaction(token), true)
				return true
			end, "1:30:1 1:30:0" },
		}
		for _, case in ipairs(answers) do
			local session, token, keyboard = reserved()
			local sent = session.writer.dispatch_transaction(token,
				function() return case[2](session.writer, session, token) end, 30, 1)
			helpers.assert_eq(sent, false, case[1])
			helpers.assert_eq(Channel.trace(keyboard), case[3], case[1])
			session.check()
		end
	end)

	helpers.it("needs the current reservation and a function", function()
		local session, token = reserved()
		local calls = 0
		local function adapter() calls = calls + 1; return session.writer.emit(30, 1) end
		helpers.assert_eq(session.writer.dispatch_transaction({}, adapter, 30, 1), false)
		helpers.assert_eq(session.writer.dispatch_transaction(token, nil, 30, 1), false)
		helpers.assert_eq(session.writer.dispatch_transaction(token, setmetatable({}, { __call = adapter }), 30, 1), false)
		helpers.assert_eq(calls, 0)
		helpers.assert_eq(session.writer.dispatch_transaction(token, adapter, 30, 1), true)
	end)

	helpers.it("cannot be nested, nor committed from its own adapter", function()
		local session, token = reserved()
		local writer, inner = session.writer, nil
		local sent = writer.dispatch_transaction(token, function()
			local first = writer.emit(30, 1)
			inner = { writer.dispatch_transaction(token, function() return true end, 31, 1),
				writer.commit_transaction(token, { 30 }) }
			return first
		end, 30, 1)
		helpers.assert_eq(inner, { false, false })
		helpers.assert_eq(sent, true)
		helpers.assert_eq(writer.commit_transaction(token, { 30 }), true, "its owner commits it afterwards")
	end)
end)

helpers.describe("uinput_writer: a dispatched event, part 2", function()
	helpers.it("holds the channel until the adapter returns, even over an ended reservation", function()
		local session, token = reserved()
		local writer, inside = session.writer, nil
		local sent = writer.dispatch_transaction(token, function()
			helpers.assert_eq(writer.release_transaction(token), true)
			inside = { writer.emit(30, 1), writer.emit_relative(0, 1), writer.release_pointer() }
			return true
		end, 30, 1)
		helpers.assert_eq(sent, false)
		helpers.assert_eq(inside, { false, false, false })
		helpers.assert_eq(writer.emit_relative(0, 1), true)
		helpers.assert_eq(writer.release_pointer(), true)

		session, token = reserved()
		writer = session.writer
		local unavailable
		sent = writer.dispatch_transaction(token, function()
			helpers.assert_eq(writer.retire_transaction(token), true)
			unavailable = writer.unavailable_for_output()
			return true
		end, 30, 1)
		helpers.assert_eq(sent, false)
		helpers.assert_eq(unavailable, false, "the adapter is still running")
		helpers.assert_eq(writer.unavailable_for_output(), true)
		session.check()
	end)
end)
