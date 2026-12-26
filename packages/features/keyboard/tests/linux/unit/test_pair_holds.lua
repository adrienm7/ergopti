--- tests/unit/keyboard/test_pair_holds.lua

--- ==============================================================================
--- MODULE: What a Pair Holds and What It Owes
--- DESCRIPTION:
--- A pair may hold modifiers or the navigation layer while its second key is
--- down, over whatever the first key holds itself. The first key then types
--- nothing of its own, on whichever keyboard it is held. When the engine is
--- retired under a held key, the event that caused it is typed again only if
--- nothing had taken that key: its release must not reach an application that
--- never saw its press.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.combination_engine_fixture")
local TapDanceFields = require("tap_hold.engine.tap_dance_fields")

local PAIR, OTHER = "caps_lock_then_tab", "left_shift_then_space"
local UP, DOWN, REPEAT = 0, 1, 2
local KEY_A, KEY_J, KEY_LEFT, KEY_ENTER = 30, 36, 105, 28
local NAV_LAYER = { [KEY_J] = { mods = {}, keys = { KEY_LEFT } } }
local HOLD_SECONDS = 0.3




helpers.describe("pair holds: what the second key holds", function()

	helpers.it("holds every modifier of the pair and lets them go in reverse", function()
		local state = Fixture.new({ tap_holds = {}, holds = { [PAIR] = "ctrl+shift" } })
		state:send("caps_lock", DOWN, 0)
		helpers.assert_eq((state:settle("tab", DOWN, 10)), "29:1 42:1")
		helpers.assert_eq((state:settle("tab", UP, 500)), "42:0 29:0")
		helpers.assert_eq(state.base.key_refs, {}, "nothing is left down")
	end)

	helpers.it("holds the navigation layer until the second key comes up", function()
		local state = Fixture.new({ tap_holds = {}, holds = { [PAIR] = "nav" }, nav_layer = NAV_LAYER })
		state:send("caps_lock", DOWN, 0)
		helpers.assert_eq((state:settle("tab", DOWN, 10)), "")
		helpers.assert_eq((state:send(KEY_J, DOWN, 20)), "105:1")
		helpers.assert_eq((state:send(KEY_J, UP, 30)), "105:0")
		state:settle("tab", UP, 500)
		helpers.assert_eq((state:send(KEY_J, DOWN, 510)), "pass", "the letter is itself again")
	end)

	helpers.it("types nothing of the first key's own once the pair took it", function()
		local state = Fixture.new({ holds = { [PAIR] = "shift" } })
		state:send("caps_lock", DOWN, 0)
		helpers.assert_eq((state:settle("tab", DOWN, 10)), "42:1")
		helpers.assert_eq((state:settle("caps_lock", UP, 50)), "29:0", "no Enter")
		helpers.assert_eq((state:settle("tab", UP, 60)), "42:0")
	end)

	helpers.it("runs the tap of a pair that also holds at its release", function()
		local state = Fixture.new({ holds = { [PAIR] = "shift" }, taps = { [PAIR] = "copy" } })
		state:send("caps_lock", DOWN, 0)
		local _, action = state:settle("tab", DOWN, 10)
		helpers.assert_nil(action, "a hold is not decided yet")
		local text, released, _, binding = state:settle("tab", UP, 60)
		helpers.assert_eq(text, "42:0 29:0")
		helpers.assert_eq(released, "copy")
		helpers.assert_eq(binding, "combination__" .. PAIR)
	end)

	helpers.it("leaves alone a typing key not yet decided", function()
		local state = Fixture.new({ keys = { "space", "tab" }, taps = { space_then_tab = "copy" },
			tap_holds = { space = { hold_modifier = "shift", time_activation_seconds = HOLD_SECONDS } }, roll_keys = { "space" } })
		state:send("space", DOWN, 0)
		local text, action = state:send("tab", DOWN, 10)
		helpers.assert_eq(text, "")
		helpers.assert_nil(action, "Space may still be a space")
		state:send("tab", UP, 20)
		state:send("space", UP, 30)
		state:send("space", DOWN, 1000)
		state.native:tick(2000)
		helpers.assert_eq(select(2, state:send("tab", DOWN, 2010)), "copy", "past its delay it is held")
	end)

	helpers.it("holds the first key of the keyboard that has its own setting", function()
		local state = Fixture.new({ taps = { [PAIR] = "copy" }, engine = {
			keyboards = { small = { keys = { caps_lock = { evdev = Fixture.CODES.caps_lock, binding = "tap_hold__caps_lock",
				config = { tap_action = "enter", hold_modifier = "alt", time_activation_seconds = HOLD_SECONDS } } } } },
			keyboard_of = function(source) return source == "small" and "small" or nil end,
		} })
		helpers.assert_eq((state:send("caps_lock", DOWN, 0, "small")), "56:1")
		local text, action = state:settle("tab", DOWN, 10, "small")
		helpers.assert_eq(text, "56:0", "the pair lifts Alt, the hold of that keyboard")
		helpers.assert_eq(action, "copy")
	end)

end)




helpers.describe("pair holds: a tap dance under way", function()

	local DELETE = Fixture.CODES.delete

	--- Delete taps twice to paste; the pair of CapsLock and Tab holds Shift.
	local function dancing()
		return Fixture.new({ tap_holds = { delete = { tap_action_2 = "paste", time_activation_seconds = HOLD_SECONDS } },
			holds = { [PAIR] = "shift" }, engine = { tap_dance_fields = TapDanceFields.parse({ max_tap_count = 2,
				tap_field = "tap_action_{n}", hold_field = "hold_{n}", at_once_keys = {}, risky_keys = {}, superseded_by = {} }) } })
	end
	local function tap_delete(state, at_ms)
		local down = state:send(DELETE, DOWN, at_ms)
		return down, (state:send(DELETE, UP, at_ms + 10))
	end

	helpers.it("types the pending tap before the pair", function()
		local state = dancing()
		state:send("caps_lock", DOWN, 0)
		tap_delete(state, 10)
		helpers.assert_eq((state:settle("tab", DOWN, 40)), "111:1 111:0 42:1")
	end)

	helpers.it("lets the pair repeat and end without ending the dance", function()
		for _, value in ipairs({ REPEAT, UP }) do
			local state = dancing()
			state:send("caps_lock", DOWN, 0)
			state:settle("tab", DOWN, 10)
			tap_delete(state, 20)
			helpers.assert_eq((state:settle("tab", value, 40)), value == UP and "42:0" or "", "Delete still waits for its second tap")
		end
	end)

	helpers.it("lifts each unwritten key once when the engine is retired", function()
		local state = dancing()
		state:send("caps_lock", DOWN, 0)
		tap_delete(state, 10)
		state:send("tab", DOWN, 40)
		helpers.assert_eq(Fixture.text(state.native:release_all()), "42:0 111:0")
	end)

end)




helpers.describe("pair holds: the event that retires the engine", function()

	local LATER = Fixture.GENERATION + 1

	--- The frame of an event read from a later connection of the keyboard.
	local function retired_by(state, key, value)
		return select(3, state:send(key, value, 100, nil, LATER))
	end

	for name, case in pairs({
		["a held tap-hold key"] = { key = "caps_lock", press = function(state) state:send("caps_lock", DOWN, 0) end },
		["a key of the layer"] = { key = KEY_J, press = function(state)
			state:send("left_alt", DOWN, 0)
			state:send(KEY_J, DOWN, 10)
		end },
		["a key whose tap ran at its press"] = { key = "escape", press = function(state) state:send("escape", DOWN, 0) end },
		["a key pressed under a modifier"] = { key = "delete", press = function(state)
			state:send("caps_lock", DOWN, 0)
			state:send("delete", DOWN, 10)
		end },
		["a character the one-shot Shift replaced"] = { key = "space", press = function(state)
			state.base:arm_one_shot(0, function() return true end)
			state:send("space", DOWN, 10)
		end },
		["the second key of a pair"] = { key = "tab", press = function(state)
			state:send("left_shift", DOWN, 0)
			state:settle("tab", DOWN, 10)
		end },
	}) do
		helpers.it("does not type again " .. name, function()
			local state = Fixture.new({ taps = { left_shift_then_tab = "copy", [OTHER] = "paste" }, nav_layer = NAV_LAYER,
				tap_holds = { caps_lock = Fixture.caps_lock(), left_alt = { hold_layer = "nav", time_activation_seconds = HOLD_SECONDS },
					escape = { tap_action = "copy" }, delete = { tap_action = "copy", hold_modifier = "shift", time_activation_seconds = HOLD_SECONDS } },
				engine = { key_text = function() return " " end, one_shot_result = function() return "-" end,
					plan_text = function() return { { keycode = KEY_ENTER, mods = {} } } end } })
			case.press(state)
			local frame = retired_by(state, case.key, UP)
			helpers.assert_true(frame.owned)
			helpers.assert_eq(frame.replay, false)
		end)
	end

	helpers.it("types again a letter that nothing took", function()
		local state = Fixture.new({ taps = { [PAIR] = "copy" } })
		state:send("caps_lock", DOWN, 0)
		helpers.assert_eq(retired_by(state, KEY_A, DOWN).replay, true)
	end)

	helpers.it("types again a key of a pair pressed alone", function()
		local state = Fixture.new({ taps = { [PAIR] = "copy" } })
		state:send(KEY_A, DOWN, 0)
		helpers.assert_eq(retired_by(state, "tab", DOWN).replay, true)
	end)

end)
