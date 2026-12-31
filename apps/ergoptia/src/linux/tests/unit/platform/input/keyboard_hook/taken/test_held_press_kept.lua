--- tests/unit/platform/input/keyboard_hook/taken/test_held_press_kept.lua

--- ==============================================================================
--- MODULE: A Taken Press Outlives A Change Of Keymap Or Keyboards
--- DESCRIPTION:
--- A consumer may hold another key on the wire in a press's place (« Touches de
--- jeu »), or take Caps Lock as a modifier of its own. Both last until the finger
--- lifts, whatever changes meanwhile.
---
--- ROOT CAUSE ENCODED:
--- The change of keymap and the new set of keyboards both forgot who had taken
--- the press, while they kept swallowing it: its release wrote nothing, so the
--- key held in its place stayed down in the application, and the modifier's owner
--- was never told that it ended. Each case below is RED on that code.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engine = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local J, E, S, CAPS_LOCK = 36, 18, 31, 58

local function yes() return true end

--- Runs a session where J is held as E and Caps Lock as a modifier.
--- @param body function Receives (session, told): told lists what the owners heard.
--- @param engine table|nil Tap-hold engine.
local function taken(body, engine)
	local told = {}
	local function owned(name, hold)
		return { consume = true, hold_code = hold,
			repeat_callback = function() told[#told + 1] = name .. " repeats"; return true end,
			release_callback = function(detail) told[#told + 1] = name .. " ends " .. detail.code end }
	end
	Dispatch.session({ engine = engine, start = {
		onConsume = function(detail) return detail.code == J and owned("key", E) or nil end,
		onHeldModifierKey = function(detail) return detail.code == CAPS_LOCK and owned("modifier") or nil end,
	} }, function(s) body(s, told) end)
end

local CHANGES = {
	["another keymap"] = function(s)
		assert_eq(s.hook.refresh_capture("azerty", function()
			s.hook.set_layout("azerty")
			s.map = s.map + 1
			return true
		end, yes), true)
	end,
	["a keyboard plugged in"] = function(s)
		s.keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND }
		for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end
		assert(s.slots[Dispatch.SECOND_SLOT], "the new keyboard is read")
	end,
}

helpers.describe("keyboard hook: a taken press across a change", function()
	helpers.it("lifts the key held in its place when the finger lifts", function()
		for name, change in pairs(CHANGES) do
			taken(function(s, told)
				s.type({ J, 1 })
				change(s)
				assert_eq(s.wire, { "18:1" }, name .. ": it stays down while the finger does")
				s.type({ J, 0 })
				assert_eq(s.wire, { "18:1", "18:0" }, name)
				assert_eq(told[#told], "key ends 36", name)
				assert_eq(s.hook.held_forwarded_keys(), {}, name)
				s.type({ J, 1 }, { J, 0 })
				assert_eq(s.written(3), { "18:1", "18:0" }, name .. ": and the next press is a new one")
			end)
		end
	end)

	helpers.it("tells the owner of a held modifier that it ended", function()
		for name, change in pairs(CHANGES) do
			taken(function(s, told)
				s.type({ CAPS_LOCK, 1 })
				change(s)
				s.type({ CAPS_LOCK, 2 }, { CAPS_LOCK, 0 })
				assert_eq(told, { "modifier repeats", "modifier ends 58" }, name)
				assert_eq({ s.wire, s.hook.isRunning() }, { {}, true }, name .. ": Caps Lock itself is never written")
			end)
		end
	end)

	helpers.it("lifts at once what the kernel says is no longer held", function()
		for _, key in ipairs({ J, CAPS_LOCK }) do
			taken(function(s, told)
				s.type({ key, 1 })
				-- Its key-up is still in the queue when the new set is taken.
				s.queue(Dispatch.KEYBOARD_SLOT, { Dispatch.EV_KEY, key, 0 }, { Dispatch.EV_KEY, S, 1 })
				s.device.down[Dispatch.KEYBOARD_SLOT] = {}
				CHANGES["a keyboard plugged in"](s)
				s.hook.pump()
				assert_eq(told, { key == J and "key ends 36" or "modifier ends 58" }, "its owner hears of one end")
				assert_eq(s.wire, key == J and { "18:1", "18:0", "31:1" } or { "31:1" })
			end)
		end
	end)
end)

helpers.describe("keyboard hook: a key held in another's place", function()
	helpers.it("is not down under a finger for the tap-hold engine", function()
		local seen
		local engine = Engine.new({ process = function(_, code, _, _, receipt)
			if code == S then seen = receipt.physical_down end
			return nil
		end }, { has_combinations = false })
		taken(function(s)
			s.type({ J, 1 }, { S, 1 })
			assert_eq({ s.wire, seen }, { { "18:1", "31:1" }, { [J] = true, [S] = true } })
		end, engine)
	end)
end)
