--- tests/unit/platform/input/keyboard_hook/ends/test_callback_ends_capture.lua

--- ==============================================================================
--- MODULE: An Event Whose Own Callback Ends The Capture
--- DESCRIPTION:
--- A callback may stop the hook, or stop it and start it again, while an event is
--- being told. The rest of that event then belongs to nobody: it is not told
--- further, writes nothing, and never ends the capture that came after it. How
--- the capture ended stays what the first cause said.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_rows")

local assert_eq = helpers.assert_eq
local EV_KEY, EV_ABS = Dispatch.EV_KEY, Dispatch.EV_ABS
local A, KEY_1, CTRL, CAPS_LOCK, LEFT, ABS_X = 30, 2, 29, 58, 0x110, 0

--- The two ways a callback ends the capture it was called from.
local ENDINGS = {
	stopped = function(s) s.hook.stop() end,
	restarted = function(s) s.hook.stop(); s.hook.start(s.start) end,
}

--- Checks that the ending the callback chose is the one that stands.
local function assert_ending(s, name)
	assert_eq(s.hook.isRunning(), name == "restarted", name)
	if name == "stopped" then assert_eq(s.hook.last_stop().reason, "owner_stop", name) end
end

helpers.describe("ended inside a callback: a digit of the number row", function()
	helpers.it("leaves nothing more to release once its hold was told", function()
		for name, ending in pairs(ENDINGS) do
			local session
			Rows.session({ start = { onHold = function() ending(session) end } }, function(s)
				session = s
				s.type({ KEY_1, 1 }, { KEY_1, 0 })
				assert_ending(s, name)
				assert_eq(s.wire, { "42:1", "2:1", "42:0", "2:0" }, name .. ": the digit is lifted once")
			end)
		end
	end)
end)

helpers.describe("ended inside a callback: the release of a modifier", function()
	helpers.it("passes nothing more once its hold was told", function()
		for name, ending in pairs(ENDINGS) do
			local session
			Dispatch.session({ start = { onHold = function() ending(session) end } }, function(s)
				session = s
				s.type({ CTRL, 1 })
				s.type({ CTRL, 0 })
				assert_ending(s, name)
				assert_eq(s.wire, { "29:1", "29:0" }, name .. ": the end of the capture let it go")
			end)
		end
	end)
end)

helpers.describe("ended inside a callback: a pointer report", function()
	--- Runs a mouse whose reports the test hears, with an engine whose due hold
	--- runs an action.
	local function pointer(on_action, body)
		local session
		local due = false
		local engine = Engines.new({ tick = function()
			if not due then return {} end
			due = false
			return { { tap = "copy" } }
		end })
		Dispatch.session({ engine = engine, pointers = { Dispatch.MOUSE }, on_tap = function() on_action(session) end,
			start = { onPointerEvent = true } }, function(s)
			session = s
			body(s, function() due = true end)
		end)
	end

	helpers.it("tells no press after a due hold's action", function()
		for name, ending in pairs(ENDINGS) do
			pointer(ending, function(s, hold)
				s.type({ A, 1, 1000 })
				hold()
				s.mouse({ EV_KEY, LEFT, 1, 2000 })
				assert_eq(s.first(s.reports), { "reset" }, name .. ": only that the mouse was closed")
				assert_ending(s, name)
			end)
		end
	end)

	helpers.it("tells no movement after the contact that moved", function()
		for name, ending in pairs(ENDINGS) do
			local session
			Dispatch.session({ pointers = { Dispatch.MOUSE }, start = { onPointerEvent = function(kind, _, value)
				if kind == "contact" and value == 9 then ending(session) end
			end } }, function(s)
				session = s
				s.mouse({ EV_ABS, ABS_X, 5 }, { EV_ABS, ABS_X, 9 })
				assert_eq(s.first(s.reports), { "contact", "contact", "reset" }, name)
				assert_ending(s, name)
			end)
		end
	end)
end)

helpers.describe("ended while a mouse is given back", function()
	helpers.it("tells no report of a mouse that could not be released", function()
		local bound = true
		local engine = Engines.new({}, { has_combinations = false, pointer_bound = function() return bound end })
		Dispatch.session({ engine = engine, pointers = { Dispatch.MOUSE },
			start = { onPointerEvent = true, onEmitRelative = function() return true end } }, function(s)
			s.type({ A, 1 }, { A, 0 })
			assert_eq(s.device.grabs, { "grab " .. Dispatch.MOUSE_SLOT })
			bound = false
			s.on.reader.ungrab = function() return false end
			s.mouse({ Dispatch.EV_REL, 0, 1 })
			assert_eq({ s.first(s.reports), s.hook.isRunning() }, { { "reset" }, false })
		end)
	end)
end)

helpers.describe("ended by a refused answer", function()
	helpers.it("passes nothing of a Caps Lock whose owner gave no receipt", function()
		Dispatch.session({ start = { onHeldModifierKey = function() return {} end } }, function(s)
			s.type({ CAPS_LOCK, 1 })
			assert_eq({ s.wire, s.physical, s.captures, s.hook.isRunning() }, { {}, {}, {}, false })
		end)
	end)

	helpers.it("presses no hold that came due behind a refused journal", function()
		local due, asked = {}, 0
		local engine = Engines.new({ tick = function()
			asked = asked + 1
			return table.remove(due, 1) or {}
		end })
		Dispatch.session({ engine = engine }, function(s)
			local refused = Engines.journal({ { rows = {} } })
			due = { { { owned_rows = {}, frame = refused } }, { { code = CTRL, value = 1, holder = "hold" } } }
			local before = asked
			s.type({ A, 1, 1000 })
			assert_eq({ asked - before, s.wire, s.hook.isRunning() }, { 1, {}, false })
		end)
	end)
end)
