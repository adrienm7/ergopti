--- tests/unit/keyboard/test_pair_two_keyboards.lua

--- ==============================================================================
--- MODULE: One Key Held on Two Keyboards
--- DESCRIPTION:
--- With two keyboards plugged in, the key of a pair can be down on both at once.
--- The kernel shows applications one key, so each press must be released by its
--- own keyboard, neither may leave a modifier down, and no pair may start until
--- the second press is let go. A press the pair already took for itself is
--- swallowed from its press to its release.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.combination_engine_fixture")

local COPY, PASTE = "caps_lock_then_tab", "left_shift_then_space"
local FIRST, SECOND = "first", "second"
local KEY_J, KEY_LEFT = 36, 105
local UP, DOWN, REPEAT = 0, 1, 2

local function session(tap_holds, spec)
	spec = spec or {}
	spec.tap_holds = tap_holds
	spec.taps = spec.taps or { [COPY] = "copy", [PASTE] = "paste" }
	return Fixture.new(spec)
end

--- What the other pair, struck on the first keyboard, runs.
local function other_pair(state, at_ms)
	state:settle("left_shift", DOWN, at_ms, FIRST)
	local _, action = state:settle("space", DOWN, at_ms + 10, FIRST)
	state:settle("space", UP, at_ms + 20, FIRST)
	state:settle("left_shift", UP, at_ms + 30, FIRST)
	return action
end




helpers.describe("one key on two keyboards: each press ends with its own release", function()

	helpers.it("keeps the hold until the second keyboard lets go", function()
		local state = session({ caps_lock = Fixture.caps_lock() })
		helpers.assert_eq(state:send("caps_lock", DOWN, 0, FIRST), "29:1")
		helpers.assert_eq(state:send("caps_lock", DOWN, 10, SECOND), "")
		helpers.assert_eq(state:send("caps_lock", UP, 20, FIRST), "", "Ctrl is still held on the second")
		helpers.assert_eq(state:send("caps_lock", UP, 30, SECOND), "29:0", "and goes up with it, with no Enter")
	end)

	helpers.it("keeps the hold of the first when the second repeats and lets go", function()
		local state = session({ caps_lock = Fixture.caps_lock() })
		state:send("caps_lock", DOWN, 0, FIRST)
		state:send("caps_lock", DOWN, 10, SECOND)
		helpers.assert_eq(state:send("caps_lock", REPEAT, 20, SECOND), "")
		helpers.assert_eq(state:send("caps_lock", UP, 30, SECOND), "")
		helpers.assert_eq(state:send("caps_lock", UP, 40, FIRST), "29:0", "nothing is left down")
	end)

	helpers.it("lets both presses of an ordinary key through", function()
		local state = session({})
		helpers.assert_eq(state:send("tab", DOWN, 0, FIRST), "pass")
		helpers.assert_eq(state:send("tab", DOWN, 10, SECOND), "pass")
		helpers.assert_eq(state:send("tab", UP, 20, SECOND), "pass")
	end)

	helpers.it("runs the action of a key with no hold for each keyboard", function()
		local state = session({ tab = { tap_action = "copy" } })
		helpers.assert_eq(select(2, state:send("tab", DOWN, 0, FIRST)), "copy")
		helpers.assert_eq(select(2, state:send("tab", DOWN, 10, SECOND)), "copy")
	end)

	helpers.it("keeps a navigation key down until both keyboards let go", function()
		local state = session({ left_alt = { hold_layer = "nav", time_activation_seconds = 0.3 } },
			{ nav_layer = { [Fixture.CODES.tab] = { mods = {}, keys = { KEY_LEFT } } } })
		state:send("left_alt", DOWN, 0, FIRST)
		helpers.assert_eq(state:send("tab", DOWN, 10, FIRST), "105:1")
		helpers.assert_eq(state:send("tab", DOWN, 20, SECOND), "")
		helpers.assert_eq(state:send("tab", UP, 30, FIRST), "", "the arrow is still held on the second")
		helpers.assert_eq(state:send("tab", UP, 40, SECOND), "105:0")
	end)

	helpers.it("swallows the whole second press of a key the pair took", function()
		local state = session({ caps_lock = Fixture.caps_lock() })
		state:send("caps_lock", DOWN, 0, FIRST)
		helpers.assert_eq(select(2, state:settle("tab", DOWN, 10, FIRST)), "copy")
		for _, value in ipairs({ DOWN, REPEAT, UP }) do
			local text, action = state:send("tab", value, 20 + value, SECOND)
			helpers.assert_eq(text, "", "event " .. value .. " types no Tab")
			helpers.assert_nil(action, "and runs no second copy")
		end
	end)

	helpers.it("drops a release whose press it never saw and keeps the key available", function()
		local state = session({ caps_lock = Fixture.caps_lock() })
		state:send("caps_lock", DOWN, 0, FIRST)
		helpers.assert_eq(state:send("caps_lock", UP, 10, SECOND), "")
		helpers.assert_eq(select(2, state:send("tab", DOWN, 20, FIRST)), "copy", "CapsLock is still held")
	end)

	helpers.it("repeats a held first key without letting it go", function()
		local state = session({ caps_lock = Fixture.caps_lock() })
		state:send("caps_lock", DOWN, 0, FIRST)
		state:send("caps_lock", REPEAT, 10, SECOND)
		helpers.assert_eq(select(2, state:send("tab", DOWN, 20, FIRST)), "copy")
	end)

end)




helpers.describe("one key on two keyboards: no pair starts meanwhile", function()

	--- CapsLock down on both keyboards.
	local function collided(tap_holds, spec)
		local state = session(tap_holds or {}, spec)
		state:send("caps_lock", DOWN, 0, FIRST)
		state:send("caps_lock", DOWN, 10, SECOND)
		return state
	end

	helpers.it("starts a pair again once the second press is released", function()
		local state = collided()
		helpers.assert_nil(other_pair(state, 20))
		state:send("caps_lock", UP, 100, FIRST)
		helpers.assert_nil(other_pair(state, 120), "the second keyboard still holds CapsLock")
		state:send("caps_lock", UP, 200, SECOND)
		helpers.assert_eq(other_pair(state, 220), "paste")
	end)

	helpers.it("waits as well for a key pressed during the collision", function()
		local state = collided()
		helpers.assert_eq(state:send("tab", DOWN, 20, FIRST), "pass")
		state:send("caps_lock", UP, 30, SECOND)
		state:send("caps_lock", UP, 40, FIRST)
		helpers.assert_nil(other_pair(state, 50), "Tab went down during the collision")
		helpers.assert_eq(state:send("tab", UP, 100, FIRST), "pass", "its release reaches the application")
		helpers.assert_eq(other_pair(state, 120), "paste")
	end)

	helpers.it("keeps the tap-hold of a key pressed during the collision", function()
		local state = session({ caps_lock = Fixture.caps_lock() })
		state:send("tab", DOWN, 0, FIRST)
		state:send("tab", DOWN, 10, SECOND)
		helpers.assert_eq(state:send("caps_lock", DOWN, 20, FIRST), "29:1")
		helpers.assert_eq(state:send("caps_lock", UP, 60, FIRST), "29:0 28:1 28:0")
	end)

	helpers.it("cancels the tap of a pair held through the collision", function()
		local state = session({}, { taps = { [COPY] = "copy", [PASTE] = "paste" }, holds = { [COPY] = "shift" } })
		state:send("caps_lock", DOWN, 0, FIRST)
		state:settle("tab", DOWN, 10, FIRST)
		state:send("caps_lock", DOWN, 20, SECOND)
		local text, action = state:settle("tab", UP, 60, FIRST)
		helpers.assert_eq(text, "42:0")
		helpers.assert_nil(action, "the pair was held, not tapped")
	end)

	helpers.it("cancels a typing key under way when a key goes down during the collision", function()
		local state = session({ delete = { hold_modifier = "shift", time_activation_seconds = 0.3 } }, { roll_keys = { "delete" } })
		state:send("tab", DOWN, 0, FIRST)
		state:send("tab", DOWN, 10, SECOND)
		state:send("delete", DOWN, 20, FIRST)
		state:send("caps_lock", DOWN, 30, FIRST)
		local text = state:send("delete", UP, 60, FIRST)
		helpers.assert_eq(text:find("111:1", 1, true), nil, "Delete is not typed")
	end)

	helpers.it("follows the same rule while the pairs are withheld", function()
		local state = collided({ caps_lock = Fixture.caps_lock() }, { capture = function() return nil end })
		helpers.assert_eq(state:send("tab", DOWN, 20, FIRST), "pass")
		helpers.assert_eq(state:send("caps_lock", UP, 30, SECOND), "")
		helpers.assert_eq(state:send("caps_lock", UP, 40, FIRST), "29:0")
	end)

	helpers.it("ignores an event that names no keyboard", function()
		local state = session({})
		state:send("tab", DOWN, 0, "")
		state:send("caps_lock", DOWN, 10, FIRST)
		helpers.assert_eq(select(2, state:send("tab", DOWN, 20, FIRST)), "copy", "no second press blocks the pair")
	end)

	helpers.it("lets a letter through on both keyboards", function()
		local state = session({})
		for _, source in ipairs({ FIRST, SECOND }) do helpers.assert_eq(state:send(KEY_J, DOWN, 0, source), "pass") end
		helpers.assert_eq(other_pair(state, 20), "paste", "a letter is in no pair and blocks none")
	end)

end)
