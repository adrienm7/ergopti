--- platform/focus/atspi/field_state.lua

--- ==============================================================================
--- MODULE: Focused Field State, In One Round Trip
--- DESCRIPTION:
--- Confirming the focused field asks its application three questions: is the
--- field still focused, is its window still active, what is its role. libatspi
--- waits for each answer before it sends the next question, so an expansion,
--- which confirms its field before the erase and again before the text, waited
--- for the application three times over each time. The questions are sent
--- together here; the application answers them in the order it receives them.
---
--- FEATURES & RATIONALE:
--- 1. Same questions, same authority: GetState and GetRole of the exact retained
---    objects, on libatspi's own accessibility bus connection, sent after the
---    request that asked for them.
--- 2. All or nothing: any answer that is missing, late, an error or of another
---    shape gives nil, and the caller asks through libatspi as before.
--- 3. Worker only: it blocks, so it is loaded by the bounded helper process.
--- ==============================================================================

local M = {}

local NativeIdentity = require("platform.focus.atspi_native_identity")

local ACCESSIBLE = "org.a11y.atspi.Accessible"
local METHOD_RETURN = 2 -- DBUS_MESSAGE_TYPE_METHOD_RETURN.
local UINT32 = 117 -- DBUS_TYPE_UINT32, 'u'.
-- The states whose bits the answers carry (AtspiStateType).
local STATE_ACTIVE, STATE_FOCUSED = 1, 12

--- Binds the libdbus this process already shares with libatspi.
--- @return table|nil port
local function bind()
	local ok_ffi, ffi = pcall(require, "ffi")
	if not ok_ffi then return nil end
	local declared = pcall(ffi.cdef, [[
		typedef struct { void *opaque[16]; } ErgoptiDBusIter;
		void *atspi_get_a11y_bus(void);
		void *dbus_message_new_method_call(const char *destination, const char *path, const char *iface, const char *method);
		void dbus_message_unref(void *message);
		int dbus_message_get_type(void *message);
		unsigned int dbus_message_has_signature(void *message, const char *signature);
		unsigned int dbus_message_iter_init(void *message, ErgoptiDBusIter *iter);
		void dbus_message_iter_recurse(ErgoptiDBusIter *iter, ErgoptiDBusIter *sub);
		int dbus_message_iter_get_arg_type(ErgoptiDBusIter *iter);
		void dbus_message_iter_get_basic(ErgoptiDBusIter *iter, void *value);
		unsigned int dbus_connection_send_with_reply(void *connection, void *message, void **pending, int timeout_ms);
		void dbus_connection_flush(void *connection);
		void dbus_pending_call_block(void *pending);
		void dbus_pending_call_cancel(void *pending);
		void *dbus_pending_call_steal_reply(void *pending);
		void dbus_pending_call_unref(void *pending);
	]])
	local ok_atspi, atspi = pcall(ffi.load, "libatspi.so.0")
	local ok_dbus, dbus = pcall(ffi.load, "libdbus-1.so.3")
	if not declared or not ok_atspi or not ok_dbus then return nil end
	return { ffi = ffi, atspi = atspi, dbus = dbus }
end

local _port = nil

--- Sends one question without waiting for its answer.
--- @return cdata|nil pending Equal to nil when it could not be sent.
local function send(port, connection, object, method, timeout_ms)
	local message = port.dbus.dbus_message_new_method_call(object.native_bus_name, object.native_object_path, ACCESSIBLE, method)
	if message == nil then return nil end
	local slot = port.ffi.new("void *[1]")
	-- libdbus empties the slot first and fills it only for a question it sent.
	port.dbus.dbus_connection_send_with_reply(connection, message, slot, timeout_ms)
	port.dbus.dbus_message_unref(message)
	return slot[0]
end

--- Waits for one answer and reads the first number it carries.
--- @param signature string "au" for a state set, whose first word holds both states; "u" for a role.
--- @return number|nil value
local function receive(port, pending, signature)
	port.dbus.dbus_pending_call_block(pending)
	local reply = port.dbus.dbus_pending_call_steal_reply(pending)
	if reply == nil then return nil end
	local value = nil
	if port.dbus.dbus_message_get_type(reply) == METHOD_RETURN
		and port.dbus.dbus_message_has_signature(reply, signature) ~= 0 then
		local iter = port.ffi.new("ErgoptiDBusIter")
		if port.dbus.dbus_message_iter_init(reply, iter) ~= 0 then
			if signature == "au" then
				local inner = port.ffi.new("ErgoptiDBusIter")
				port.dbus.dbus_message_iter_recurse(iter, inner)
				iter = inner
			end
			if port.dbus.dbus_message_iter_get_arg_type(iter) == UINT32 then
				local word = port.ffi.new("uint32_t[1]")
				port.dbus.dbus_message_iter_get_basic(iter, word)
				value = tonumber(word[0])
			end
		end
	end
	port.dbus.dbus_message_unref(reply)
	return value
end

local function has(states, state) return states % 2 ^ (state + 1) >= 2 ^ state end

--- Sends the questions together and reads their answers, all or nothing.
--- @param questions table Ordered { object, method, signature }; each answered one gets its value.
--- @param timeout_ms number Longest wait for the answers.
--- @return boolean complete True when every question has its value.
local function exchange(questions, timeout_ms)
	if _port == nil then _port = bind() or false end
	local port = _port
	if not port then return false end
	local connection = port.atspi.atspi_get_a11y_bus()
	if connection == nil then return false end
	local complete = true
	for _, question in ipairs(questions) do
		question.pending = send(port, connection, question.object, question.method, timeout_ms)
		complete = complete and question.pending ~= nil
	end
	port.dbus.dbus_connection_flush(connection)
	for _, question in ipairs(questions) do
		if question.pending ~= nil then
			if complete then
				question.value = receive(port, question.pending, question.signature)
				complete = question.value ~= nil
			else
				port.dbus.dbus_pending_call_cancel(question.pending)
			end
			port.dbus.dbus_pending_call_unref(question.pending)
		end
	end
	return complete
end

--- Asks the field's application for the field's state, its window's and its role.
--- @param field table|nil { native_bus_name, native_object_path } of the retained field.
--- @param window table|nil The same of its retained window.
--- @param timeout_ms number Longest wait for the answers.
--- @return table|nil answer { focused = boolean, active = boolean, role = number }.
function M.ask(field, window, timeout_ms)
	if type(field) ~= "table" or type(window) ~= "table" then return nil end
	local questions = {
		{ object = field, method = "GetState", signature = "au" },
		{ object = window, method = "GetState", signature = "au" },
		{ object = field, method = "GetRole", signature = "u" },
	}
	if not exchange(questions, timeout_ms) then return nil end
	return { focused = has(questions[1].value, STATE_FOCUSED), active = has(questions[2].value, STATE_ACTIVE),
		role = questions[3].value }
end

--- The same for the two native objects the worker retains.
--- @param field cdata Retained AtspiAccessible of the field.
--- @param window cdata Retained AtspiAccessible of its window.
--- @param timeout_ms number Longest wait for the answers.
--- @return table|nil answer As ask(), nil to ask libatspi one question at a time.
function M.of_nodes(field, window, timeout_ms)
	if not NativeIdentity.capture then return nil end
	return M.ask(NativeIdentity.capture(field), NativeIdentity.capture(window), timeout_ms)
end

--- Asks one retained object's application for its role now, never libatspi's
--- cached one. No event is delivered while it waits.
--- @param node cdata Retained AtspiAccessible.
--- @param timeout_ms number Longest wait for the answer.
--- @return number|nil role nil without an answer in time.
function M.role_of(node, timeout_ms)
	local object = NativeIdentity.capture and NativeIdentity.capture(node)
	if type(object) ~= "table" then return nil end
	local question = { object = object, method = "GetRole", signature = "u" }
	return exchange({ question }, timeout_ms) and question.value or nil
end

--- Test seam: replaces the native libraries; nil binds the real ones again.
--- @param port table|nil { ffi, atspi, dbus }
function M._set_port_for_test(port) _port = port end

return M
