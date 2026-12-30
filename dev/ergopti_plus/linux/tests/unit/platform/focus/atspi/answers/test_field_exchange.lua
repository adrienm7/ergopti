--- tests/unit/platform/focus/atspi/answers/test_field_exchange.lua

--- ==============================================================================
--- MODULE: Grouped Field Questions Tests
--- DESCRIPTION:
--- The questions about a retained field go to its own application on the shared
--- accessibility connection, and only typed answers in time are read. Whatever
--- happens, each message, reply and pending call is given back once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bus = require("tests.support.platform.atspi_answers_bus")
local Library = require("tests.support.platform.atspi_answers_library")
local Native = require("tests.support.platform.atspi_answers_native")

local ACCESSIBLE = "org.a11y.atspi.Accessible"
local ACTIVE, FOCUSED = 2 ^ 1, 2 ^ 12

--- Runs a body over an application that answers for one field and its window.
--- @param changes table Replies by "<path> <method>", over good ones.
--- @param body function Receives the adapter, the field, the window, the bus and the stand-in.
local function with_application(changes, body)
	local replies = { ["/field GetState"] = { signature = "au", values = { FOCUSED, 0 } },
		["/window GetState"] = { signature = "au", values = { ACTIVE, 0 } },
		["/field GetRole"] = { signature = "u", values = { 61 } } }
	for key, reply in pairs(changes) do replies[key] = reply end
	local native = Library.new()
	local bus = Bus.install(native, replies)
	Native.with(native, function()
		body(require("platform.focus.atspi.field_state"), Library.node({ bus = ":1.7", path = "/field" }),
			Library.node({ bus = ":1.8", path = "/window" }), bus, native)
	end)
end

--- The answer about the retained field and window.
local function ask(changes)
	local answer
	with_application(changes or {}, function(State, field, window) answer = State.of_nodes(field, window, 250) end)
	return answer
end

--- The state set reply of one word.
local function states(word) return { signature = "au", values = { word, 0 } } end

helpers.describe("grouped field questions on the accessibility bus", function()
	helpers.it("asks each object's own application, within the time given", function()
		with_application({}, function(State, field, window, bus)
			helpers.assert_eq(State.of_nodes(field, window, 250), { focused = true, active = true, role = 61 })
			helpers.assert_eq(bus.sent, { { ":1.7", ACCESSIBLE, "/field GetState", 250 },
				{ ":1.8", ACCESSIBLE, "/window GetState", 250 }, { ":1.7", ACCESSIBLE, "/field GetRole", 250 } })
			helpers.assert_eq(bus.flushed, 3, "all are sent before the first wait")
		end)
	end)

	helpers.it("reads one state among the others, never its neighbours", function()
		for _, case in ipairs({ { FOCUSED, true }, { 2 ^ 32 - 1, true }, { FOCUSED - 1, false }, { FOCUSED * 2, false }, { 0, false } }) do
			helpers.assert_eq(ask({ ["/field GetState"] = states(case[1]) }).focused, case[2], "focused in " .. case[1])
		end
		for _, case in ipairs({ { ACTIVE, true }, { ACTIVE + 1, true }, { 1, false }, { ACTIVE * 2, false }, { 0, false } }) do
			helpers.assert_eq(ask({ ["/window GetState"] = states(case[1]) }).active, case[2], "active in " .. case[1])
		end
	end)

	helpers.it("answers nothing on an answer of another shape", function()
		local bad = { { type = 3, signature = "au", values = { FOCUSED } }, { type = 3, signature = "u", values = { 61 } },
			{ signature = "s", values = { "x" } }, { signature = "au", values = {} }, { signature = "au" }, { signature = "u" },
			false, "refused", "disconnected" }
		for index, reply in ipairs(bad) do
			for _, key in ipairs({ "/field GetState", "/window GetState", "/field GetRole" }) do
				helpers.assert_nil(ask({ [key] = reply }), key .. " bad reply " .. index)
			end
		end
	end)

	helpers.it("waits for nothing once a question could not be sent, and drops the ones that were", function()
		with_application({ ["/window GetState"] = "refused" }, function(State, field, window, bus, native)
			helpers.assert_nil(State.of_nodes(field, window, 250))
			helpers.assert_nil(native.calls.dbus_pending_call_block)
			helpers.assert_eq(bus.canceled, { "/field GetState", "/field GetRole" })
		end)
	end)

	helpers.it("waits for no further answer after a bad one", function()
		with_application({ ["/field GetState"] = false }, function(State, field, window, bus, native)
			helpers.assert_nil(State.of_nodes(field, window, 250))
			helpers.assert_eq(native.calls.dbus_pending_call_block, 1)
			helpers.assert_eq(bus.canceled, { "/window GetState", "/field GetRole" })
		end)
	end)

	helpers.it("answers nothing when a message cannot be made", function()
		with_application({}, function(State, field, window, _, native)
			native.faults.dbus_message_new_method_call = { silent = true }
			helpers.assert_nil(State.of_nodes(field, window, 250))
			helpers.assert_nil(native.calls.dbus_connection_send_with_reply)
		end)
	end)
end)

helpers.describe("grouped field questions without their means", function()
	helpers.it("answers nothing without an accessibility bus", function()
		with_application({}, function(State, field, window, bus)
			bus.connection = nil
			helpers.assert_nil(State.of_nodes(field, window, 250))
			helpers.assert_eq(bus.sent, {})
		end)
	end)

	helpers.it("answers nothing for an object without an exact identity", function()
		with_application({}, function(State, field, window, bus)
			local unknown = Library.node({ bus = "org.a11y.Bus" })
			helpers.assert_nil(State.of_nodes(unknown, window, 250))
			helpers.assert_nil(State.of_nodes(field, unknown, 250))
			helpers.assert_nil(State.role_of(unknown, 250))
			helpers.assert_eq(bus.sent, {})
			helpers.assert_eq(State.role_of(field, 250), 61)
		end)
	end)

	helpers.it("answers nothing where identities cannot be read at all", function()
		with_application({}, function(State, field, window)
			local Identity = require("platform.focus.atspi_native_identity")
			local capture = Identity.capture
			Identity.capture = nil
			local called, answer, role = pcall(function() return State.of_nodes(field, window, 250), State.role_of(field, 250) end)
			Identity.capture = capture
			helpers.assert_eq({ called, answer, role }, { true })
		end)
	end)

	helpers.it("binds its libraries once, found or not", function()
		with_application({}, function(State, field, window, _, native)
			native.loads = {}
			for _ = 1, 2 do helpers.assert_eq(State.role_of(field, 250), 61) end
			helpers.assert_eq(native.loads, { "libatspi.so.0", "libdbus-1.so.3" })
			helpers.assert_true(State.of_nodes(field, window, 250).focused)
		end)
		for _, missing in ipairs({ "libatspi.so.0", "libdbus-1.so.3", "declarations" }) do
			with_application({}, function(State, field, _, bus, native)
				-- The identities are bound before the libraries go.
				local Identity = require("platform.focus.atspi_native_identity")
				helpers.assert_not_nil(Identity.capture)
				if missing == "declarations" then native.ffi.cdef = function() error("attempt to redefine") end
				else native.libraries[missing] = nil end
				native.loads = {}
				for _ = 1, 2 do helpers.assert_nil(State.role_of(field, 250), missing) end
				helpers.assert_eq(bus.sent, {}, missing)
				helpers.assert_eq(#native.loads, 2, "a missing library is not looked for at each question")
			end)
		end
	end)

	helpers.it("answers nothing without the ffi", function()
		local field = { native_bus_name = ":1.7", native_object_path = "/field" }
		Native.with(nil, function()
			helpers.assert_nil(require("platform.focus.atspi.field_state").ask(field, field, 250))
		end)
	end)
end)
