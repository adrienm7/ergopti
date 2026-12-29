--- tests/unit/platform/input/keyboard_hook/dispatch/test_held_through_loss.lua

--- ==============================================================================
--- MODULE: A Taken Press Outlives Lost Events
--- DESCRIPTION:
--- A consumer may hold a key on the wire in a press's place (« Touches de jeu »,
--- often the same key), or take Caps Lock as a modifier of its own. When the
--- kernel drops events meanwhile, both last as long as the finger stays, and both
--- end when the kernel says that it left.
---
--- ROOT CAUSE ENCODED:
--- The recovery from lost events forgot who had taken each press. A key held as
--- itself stayed down in the application for good, one held in another's place
--- went up under the finger, Caps Lock was written although it was a modifier,
--- and no owner heard of the end. Each case below is RED on that code.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")

local assert_eq = helpers.assert_eq
local A, S, J, E, CAPS_LOCK = 30, 31, 36, 18, 58
local DROPPED, REPORT = { Dispatch.EV_SYN, 3, 0 }, { Dispatch.EV_SYN, 0, 0 }

--- Runs a session where A is held as itself, J as E and Caps Lock as a modifier.
--- @param body function Receives (session, told): told lists what the owners heard.
local function taken(body)
	local told = {}
	local function owned(code, hold)
		return { consume = true, hold_code = hold, repeat_callback = function() return true end,
			release_callback = function(detail) told[#told + 1] = "ends " .. detail.code end }
	end
	Dispatch.session({ start = {
		onConsume = function(detail)
			if detail.code == A then return owned(A, A) end
			if detail.code == J then return owned(J, E) end
		end,
		onHeldModifierKey = function(detail) return detail.code == CAPS_LOCK and owned(CAPS_LOCK) or nil end,
	} }, function(s) body(s, told) end)
end

--- Loses events of the keyboard, whose keys are then `down`.
local function lose_events(s, down)
	s.keyboard(DROPPED)
	s.device.down[Dispatch.KEYBOARD_SLOT] = down
	s.keyboard(REPORT)
	assert_eq(s.hook.isRunning(), true)
end

local HELD_AS = { [A] = A, [J] = E }

helpers.describe("keyboard hook: a taken press when events are lost", function()
	helpers.it("keeps its key down until the finger lifts", function()
		for key, held in pairs(HELD_AS) do
			taken(function(s, told)
				s.type({ key, 1 })
				lose_events(s, { [key] = true })
				assert_eq({ s.wire, s.hook.held_forwarded_keys(), told }, { { held .. ":1" }, { held }, {} }, "key " .. key)
				s.type({ key, 0 })
				assert_eq({ s.wire, s.hook.held_forwarded_keys(), told }, { { held .. ":1", held .. ":0" }, {}, { "ends " .. key } }, "key " .. key)
			end)
		end
	end)

	helpers.it("ends when the kernel says that the finger lifted meanwhile", function()
		for key, held in pairs(HELD_AS) do
			taken(function(s, told)
				s.type({ key, 1 })
				lose_events(s, {})
				assert_eq({ s.wire, s.hook.held_forwarded_keys(), told }, { { held .. ":1", held .. ":0" }, {}, { "ends " .. key } }, "key " .. key)
				s.type({ S, 1 }, { S, 0 })
				assert_eq(s.written(3), { "31:1", "31:0" })
			end)
		end
	end)

	helpers.it("leaves Caps Lock a modifier, and tells its owner of the one end", function()
		for _, still in ipairs({ true, false }) do
			taken(function(s, told)
				s.type({ CAPS_LOCK, 1 })
				lose_events(s, still and { [CAPS_LOCK] = true } or {})
				assert_eq(told, still and {} or { "ends 58" })
				if still then s.type({ CAPS_LOCK, 0 }) end
				assert_eq({ told, s.wire }, { { "ends 58" }, {} }, "Caps Lock itself is never written")
			end)
		end
	end)

	helpers.it("leaves the key it held to a finger that pressed that key too", function()
		taken(function(s, told)
			s.type({ J, 1 }, { E, 1 })
			lose_events(s, { [J] = true, [E] = true })
			s.type({ J, 0 })
			assert_eq({ s.hook.held_forwarded_keys(), told }, { { E }, { "ends 36" } })
			s.type({ E, 0 })
			assert_eq(s.hook.held_forwarded_keys(), {})
		end)
	end)

	helpers.it("counts no key down that a finger lifted since", function()
		taken(function(s)
			s.type({ J, 1 }, { E, 1 }, { E, 0 })
			local held = s.hook.held_forwarded_keys()
			lose_events(s, { [J] = true })
			assert_eq(s.hook.held_forwarded_keys(), held)
		end)
	end)
end)
