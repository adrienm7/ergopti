--- tests/unit/platform/input/keyboard_hook/taken/test_engine_retired_under_keys.lua

--- ==============================================================================
--- MODULE: Keys Held When The Tap-Hold Engine Or Their Keyboard Goes
--- DESCRIPTION:
--- An unplugged keyboard, or new tap-hold settings, retire the engine and the home
--- row under fingers that may stay down. What the application has of each key
--- must still go up: with its finger, or with the keyboard that leaves.
---
--- ROOT CAUSE ENCODED:
--- A key the engine had let through was swallowed until its release, which the
--- application then never saw, and the home row was not told of the keyboard that
--- left, so its Ctrl stayed down. Each case below is RED on that code.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local TapHold = require("tap_hold.engine.engine")

local assert_eq = helpers.assert_eq
local FIRST, SECOND = Dispatch.KEYBOARD_SLOT, Dispatch.SECOND_SLOT
local A, S, B, SPACE, CAPS_LOCK = 30, 31, 48, 57, 58
local STEP_US = 10000

--- Runs a session on two keyboards. `press(slot, code, value)` is ten
--- milliseconds after the previous one.
--- @param fields table
--- @param body function Receives (session, press).
local function two_keyboards(fields, body)
	fields.keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND }
	Dispatch.session(fields, function(s)
		local at_us = 1000000
		body(s, function(slot, code, value)
			at_us = at_us + STEP_US
			s.now = at_us / 1000
			s.queue(slot, { Dispatch.EV_KEY, code, value, at_us })
			s.hook.pump()
		end)
	end)
end

--- The second keyboard is unplugged, and the watchdog sees it.
local function unplug(s)
	s.queue(SECOND, { fatal = "gone" })
	s.hook.pump()
	s.keyboards = { Dispatch.KEYBOARD }
	for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end
	assert_eq(s.hook.isRunning(), true)
end

local function engine()
	return TapHold.new({ roll_keys = { "space" }, tap_min_ms = 50, lone_tap_max_ms = 0, one_shot_timeout_ms = 2000, keys = {
		caps_lock = { tap_action = "enter", hold_modifier = "ctrl", time_activation_seconds = 0.35 },
		space = { tap_action = "space", hold_modifier = "shift", time_activation_seconds = 0.2 },
	} })
end

local ENDS = {
	["another keyboard leaves"] = function(s, press)
		press(SECOND, CAPS_LOCK, 1)
		unplug(s)
	end,
	["other tap-hold settings"] = function(s) assert(s.hook.set_remapper(engine()) ~= false) end,
}

--- A rolled over Space, still held when Space goes up.
local function roll(press)
	press(FIRST, SPACE, 1)
	press(FIRST, A, 1)
	press(FIRST, SPACE, 0)
end

helpers.describe("keyboard hook: keys held when the engine is retired", function()
	helpers.it("go up in the application with their finger", function()
		for name, change in pairs(ENDS) do
			two_keyboards({ engine = engine() }, function(s, press)
				roll(press)
				assert_eq(s.wire, { "57:1", "57:0", "30:1" })
				change(s, press)
				press(FIRST, A, 0)
				assert_eq({ s.hook.held_forwarded_keys(), s.wire[#s.wire] }, { {}, "30:0" }, name)
			end)
		end
	end)

	helpers.it("go up with their finger when a consumer holds another in their place", function()
		for name, change in pairs(ENDS) do
			local told = {}
			local fields = { engine = engine(), start = { onConsume = function(detail)
				return detail.code == A and { consume = true, hold_code = S, repeat_callback = function() return true end,
					release_callback = function() told[#told + 1] = "ends" end } or nil
			end } }
			two_keyboards(fields, function(s, press)
				roll(press)
				change(s, press)
				assert_eq(told, {}, name .. ": the finger stays")
				press(FIRST, A, 0)
				assert_eq({ s.hook.held_forwarded_keys(), told }, { {}, { "ends" } }, name)
			end)
		end
	end)
end)

helpers.describe("keyboard hook: home row keys of a keyboard that leaves", function()
	helpers.it("let go of the modifier they held", function()
		two_keyboards({}, function(s, press)
			s.hook.set_home_row(Dispatch.HOME_ROW)
			press(SECOND, A, 1)
			s.now = s.now + 300
			s.hook.pump()
			assert_eq(s.wire, { "29:1" }, "Ctrl is held")
			unplug(s)
			press(FIRST, B, 1)
			press(FIRST, B, 0)
			assert_eq(s.wire, { "29:1", "29:0", "48:1", "48:0" }, "and the next letter is no shortcut")
		end)
	end)

	helpers.it("leave nothing down when they were still undecided", function()
		two_keyboards({}, function(s, press)
			s.hook.set_home_row(Dispatch.HOME_ROW)
			press(SECOND, A, 1)
			press(SECOND, B, 1)
			unplug(s)
			local written = #s.wire
			s.now = s.now + 500
			s.hook.pump()
			assert_eq({ s.hook.held_forwarded_keys(), #s.wire - written }, { {}, 0 }, "no delay decides for it later")
		end)
	end)

	helpers.it("keep the modifier when a keyboard is plugged in instead", function()
		Dispatch.session({}, function(s)
			s.hook.set_home_row(Dispatch.HOME_ROW)
			s.type({ A, 1 })
			s.now = s.now + 300
			s.hook.pump()
			s.keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND }
			for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end
			assert_eq(s.wire, { "29:1" })
			s.now = s.now + 300
			s.type({ A, 0 })
			assert_eq(s.wire, { "29:1", "29:0" })
		end)
	end)
end)
