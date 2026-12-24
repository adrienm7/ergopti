--- tests/unit/platform/focus/atspi/test_field_state.lua

--- ==============================================================================
--- MODULE: Focused Field State Tests
--- DESCRIPTION:
--- The three questions that confirm a field are sent before any answer is waited
--- for, each answer is read from its own reply, and anything short of three good
--- answers gives nil, so that the caller asks through libatspi instead. The
--- scripted libdbus records the order of the calls and hands out the replies.
--- ==============================================================================

local helpers = require("tests.helpers")
local FieldState = require("platform.focus.atspi.field_state")

local ACTIVE, FOCUSED = 2 ^ 1, 2 ^ 12
local FIELD = { native_bus_name = ":1.7", native_object_path = "/field" }
local WINDOW = { native_bus_name = ":1.7", native_object_path = "/window" }

--- A libdbus whose replies are given by object path and method.
--- @param replies table { ["/field GetState"] = { signature, value } | "error" | "silence" | "refused" }
--- @return table port
--- @return table log
local function scripted(replies)
	local log, live = {}, { messages = 0, pending = 0 }
	local port = {
		ffi = { new = function() return {} end },
		atspi = { atspi_get_a11y_bus = function() return "bus" end },
		dbus = {
			dbus_message_new_method_call = function(bus, path, iface, method)
				helpers.assert_eq({ bus, iface }, { ":1.7", "org.a11y.atspi.Accessible" })
				live.messages = live.messages + 1
				return { key = path .. " " .. method }
			end,
			dbus_message_unref = function() live.messages = live.messages - 1 end,
			dbus_connection_send_with_reply = function(connection, message, slot, timeout_ms)
				helpers.assert_eq({ connection, timeout_ms }, { "bus", 1000 })
				log[#log + 1] = "ask " .. message.key
				if replies[message.key] == "refused" then return 0 end
				live.pending = live.pending + 1
				slot[0] = { key = message.key }
				return 1
			end,
			dbus_connection_flush = function() log[#log + 1] = "flush" end,
			dbus_pending_call_block = function(pending) log[#log + 1] = "wait " .. pending.key end,
			dbus_pending_call_cancel = function(pending) log[#log + 1] = "cancel " .. pending.key end,
			dbus_pending_call_unref = function() live.pending = live.pending - 1 end,
			dbus_pending_call_steal_reply = function(pending)
				local reply = replies[pending.key]
				if reply == "silence" then return nil end
				live.messages = live.messages + 1
				return reply == "error" and { kind = 3 } or { kind = 2, signature = reply[1], value = reply[2] }
			end,
			dbus_message_get_type = function(reply) return reply.kind end,
			dbus_message_has_signature = function(reply, signature) return reply.signature == signature and 1 or 0 end,
			dbus_message_iter_init = function(reply, iter) iter.reply = reply; return 1 end,
			dbus_message_iter_recurse = function(iter, inner) inner.reply = iter.reply end,
			dbus_message_iter_get_arg_type = function(iter) return iter.reply.value and 117 or 0 end,
			dbus_message_iter_get_basic = function(iter, word) word[0] = iter.reply.value end,
		},
	}
	return port, log, live
end

local function replies(changes)
	local all = { ["/field GetState"] = { "au", FOCUSED + 256 }, ["/window GetState"] = { "au", ACTIVE + 256 },
		["/field GetRole"] = { "u", 61 } }
	for key, value in pairs(changes or {}) do all[key] = value end
	return all
end

local function ask(changes)
	local port, log, live = scripted(replies(changes))
	FieldState._set_port_for_test(port)
	local called, answer = pcall(FieldState.ask, FIELD, WINDOW, 1000)
	FieldState._set_port_for_test(nil)
	assert(called, answer)
	helpers.assert_eq(live, { messages = 0, pending = 0 }, "every native message and call is released")
	return answer, log
end

helpers.describe("focused field state (expansion-focus-round-trips)", function()
	helpers.it("sends the three questions before it waits for the first answer", function()
		local answer, log = ask()
		helpers.assert_eq(answer, { focused = true, active = true, role = 61 })
		helpers.assert_eq(log, { "ask /field GetState", "ask /window GetState", "ask /field GetRole", "flush",
			"wait /field GetState", "wait /window GetState", "wait /field GetRole" })
	end)

	helpers.it("reads each verdict from its own object's answer", function()
		helpers.assert_eq(ask({ ["/field GetState"] = { "au", ACTIVE } }), { focused = false, active = true, role = 61 })
		helpers.assert_eq(ask({ ["/window GetState"] = { "au", FOCUSED } }), { focused = true, active = false, role = 61 })
		helpers.assert_eq(ask({ ["/field GetRole"] = { "u", 40 } }).role, 40, "a password field keeps its role")
	end)

	helpers.it("answers nothing unless the three answers are good", function()
		for _, key in ipairs({ "/field GetState", "/window GetState", "/field GetRole" }) do
			for _, bad in ipairs({ "error", "silence", "refused", { "s", 1 }, { key:match("Role") and "u" or "au" } }) do
				helpers.assert_nil(ask({ [key] = bad }), key)
			end
		end
	end)

	helpers.it("(focus-silent-role) asks a retained field its role alone, and answers nothing without a good reply", function()
		local Identity = require("platform.focus.atspi_native_identity")
		local capture = Identity.capture
		local function role(reply)
			local port, log, live = scripted({ ["/field GetRole"] = reply })
			FieldState._set_port_for_test(port)
			Identity.capture = function(node) helpers.assert_eq(node, "node"); return FIELD end
			local called, value = pcall(FieldState.role_of, "node", 1000)
			FieldState._set_port_for_test(nil)
			Identity.capture = capture
			assert(called, value)
			helpers.assert_eq(live, { messages = 0, pending = 0 }, "every native message and call is released")
			return value, log
		end
		local value, log = role({ "u", 40 })
		helpers.assert_eq(value, 40)
		helpers.assert_eq(log, { "ask /field GetRole", "flush", "wait /field GetRole" })
		for _, bad in ipairs({ "error", "silence", "refused", { "s", 40 } }) do helpers.assert_nil((role(bad))) end
	end)

	helpers.it("answers nothing for an object without an exact identity", function()
		helpers.assert_nil(FieldState.ask(nil, WINDOW, 1000))
		helpers.assert_nil(FieldState.ask(FIELD, nil, 1000))
	end)
end)

helpers.describe("retained field check over one round trip", function()
	local Focus = require("platform.focus.atspi_focus")

	--- @param answer table|nil What field_state answers.
	local function check(answer)
		local asked = 0
		local function library(value) return function() asked = asked + 1; return value end end
		local snapshot, conclusive = Focus._check_native_watch_focus({ focus = "field", window = "window",
			snapshot = { native_bus_name = ":1.7", native_object_path = "/field" },
			backend = { field_state = function(field, window)
				helpers.assert_eq({ field, window }, { "field", "window" })
				return answer
			end, clear = function() end, focused = library(true), active = library(true), role = library(61) } })
		return snapshot, conclusive, asked
	end

	helpers.it("admits, withholds and falls back as the one-by-one check does", function()
		local snapshot, conclusive, asked = check({ focused = true, active = true, role = 40 })
		helpers.assert_eq({ snapshot.role, conclusive, asked }, { 40, true, 0 })
		helpers.assert_eq({ check({ focused = false, active = true, role = 61 }) }, { nil, false, 0 })
		helpers.assert_eq({ check({ focused = true, active = false, role = 61 }) }, { nil, false, 0 })
		snapshot, conclusive, asked = check(nil)
		helpers.assert_eq({ snapshot.role, conclusive, asked }, { 61, true, 3 }, "no answer asks libatspi")
	end)
end)
