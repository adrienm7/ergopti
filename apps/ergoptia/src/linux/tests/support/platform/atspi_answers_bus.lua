--- tests/support/platform/atspi_answers_bus.lua

--- ==============================================================================
--- MODULE: Scripted Accessibility Bus
--- DESCRIPTION:
--- The part of libdbus the grouped field questions use: one shared connection,
--- replies that wait until they are collected, and typed arguments that can only
--- be read as what they are.
--- ==============================================================================

local M = {}

-- D-Bus type codes: 'u' and 'a'.
local UINT32, ARRAY = 117, 97

--- Creating, sending and collecting messages.
local function message_functions(native, bus, functions)
	function functions.dbus_message_new_method_call(destination, path, interface, method)
		return native.lend({ kind = "call", key = path .. " " .. method, destination = destination, interface = interface })
	end
	function functions.dbus_connection_send_with_reply(connection, message, slot, timeout_ms)
		assert(connection == bus.connection, "sent on another connection")
		native.held(message)
		bus.sent[#bus.sent + 1] = { message.destination, message.interface, message.key, timeout_ms }
		if bus.replies[message.key] == "refused" then return 0 end
		if bus.replies[message.key] == "disconnected" then return 1 end
		slot[0] = native.lend({ kind = "pending", key = message.key })
		return 1
	end
	function functions.dbus_connection_flush(connection)
		assert(connection == bus.connection, "flushed another connection")
		bus.flushed = #bus.sent
	end
	function functions.dbus_pending_call_block(pending) native.held(pending).done = bus.flushed ~= nil end
	function functions.dbus_pending_call_cancel(pending) bus.canceled[#bus.canceled + 1] = native.held(pending).key end
	function functions.dbus_pending_call_steal_reply(pending)
		assert(native.held(pending).done, "a reply is collected after it was waited for")
		local reply = bus.replies[pending.key]
		if not reply then return nil end
		return native.lend({ kind = "reply", type = reply.type or 2, signature = reply.signature, values = reply.values })
	end
end

--- Reading the arguments of one reply.
local function argument_functions(native, functions)
	function functions.dbus_message_get_type(message) return native.held(message).type end
	function functions.dbus_message_has_signature(message, signature)
		return native.held(message).signature == signature and 1 or 0
	end
	function functions.dbus_message_iter_init(message, iterator)
		native.held(message)
		if not message.values then return 0 end
		iterator.type, iterator.values = message.signature == "au" and ARRAY or UINT32, message.values
		return 1
	end
	function functions.dbus_message_iter_recurse(iterator, inner)
		assert(iterator.type == ARRAY, "only a container is entered")
		inner.type, inner.values = iterator.values[1] and UINT32 or 0, iterator.values
	end
	function functions.dbus_message_iter_get_arg_type(iterator) return iterator.type end
	function functions.dbus_message_iter_get_basic(iterator, word)
		assert(iterator.type == UINT32, "only a basic value is copied")
		word[0] = iterator.values[1]
	end
end

--- Adds the message bus to a stand-in of the accessibility library.
--- @param native table From atspi_answers_library.new().
--- @param replies table ["<path> <method>"] = { type, signature, values }, "refused", "disconnected" or nothing.
--- @return table bus { sent, canceled, connection }
function M.install(native, replies)
	local bus = { replies = replies, sent = {}, canceled = {}, connection = { kind = "connection" } }
	local functions = {
		dbus_message_unref = native.give_back,
		dbus_pending_call_unref = native.give_back,
	}
	message_functions(native, bus, functions)
	argument_functions(native, functions)
	native.define("libdbus-1.so.3", functions)
	native.extend("libatspi.so.0", { atspi_get_a11y_bus = function() return bus.connection end })
	return bus
end

return M
