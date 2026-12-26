--- tests/unit/keyboard/engine/generator_rules/test_generator_rules_tap_dance_presses.lua

--- ==============================================================================
--- MODULE: The Presses of a Tap Dance
--- DESCRIPTION:
--- A key that does something else when tapped twice has one manipulator per
--- press: what the second one sends at once, what the first keeps for the next
--- press or the end of the wait, and the ones that only hold, which count no tap.
--- ==============================================================================

local helpers = require("tests.helpers")
local RuleBench = require("tests.unit.keyboard.engine.generator_rules.rule_bench")
local action, key, set, when = RuleBench.action, RuleBench.key, RuleBench.set, RuleBench.when
local tracked = RuleBench.tracked

local TWICE = require("keyboard.engine.runtime.defaults").tap_dance_fields.taps[2]
local LAYER_ON, LAYER_OFF = set("layer_active", 1), set("layer_active", 0)

local ACTIONS = {
	action("a", { key("a") }), action("ab", { key("a"), key("b") }), action("z", { key("z") }),
	action("copy", { key("c", "left_command") }), action("cmd", { key("left_command") }),
	action("backspace", { key("delete_or_backspace") }),
	action("nav", { LAYER_ON }, { karabiner_to_after_key_up = { LAYER_OFF } }),
}

--- The manipulators of a key with a double tap.
local function presses(key_code, tap, hold, twice, heard)
	local rules = RuleBench.new():rules({ actions = ACTIONS, keys = { RuleBench.key_def(key_code) },
		taps = { [key_code] = { tap = tap, hold = hold, [TWICE] = twice } }, state = { control_signals_heard = heard or false } })
	return rules[1].manipulators
end

--- The events of a list but the dance's own counters.
local function outputs(events, key_code)
	local found = {}
	for _, event in ipairs(events or {}) do
		local variable = event.set_variable and event.set_variable.name
		if not (variable and variable:find("ke_held_" .. key_code .. "_dance", 1, true)) then
			local plain = RuleBench.copy_of(event)
			plain.conditions = nil
			found[#found + 1] = plain
		end
	end
	return found
end

helpers.describe("the second press of a double tap, its key without a hold", function()
	-- The action of the double tap, its events, those of its release.
	for twice, events in pairs({ z = { key("z") }, ab = { key("a"), key("b") }, nav = { LAYER_ON } }) do
		helpers.it("sends " .. twice .. " at once, and its release undoes it", function()
			local second = presses("caps_lock", "a", "none", twice)[1]
			local expected = tracked("caps_lock", { down = events, up = twice == "nav" and { LAYER_OFF } or nil })
			helpers.assert_eq(outputs(second.to, "caps_lock"), expected.to)
			helpers.assert_eq(outputs(second.to_after_key_up, "caps_lock"), expected.to_after_key_up)
			helpers.assert_nil(second.to_delayed_action)
		end)
	end

	helpers.it("announces a command", function()
		local second = presses("caps_lock", "a", "none", "copy", true)[1]
		helpers.assert_eq(outputs(second.to, "caps_lock"),
			tracked("caps_lock", { down = { RuleBench.COMMAND, key("c", "left_command") } }).to)
	end)
end)

helpers.describe("the first press of a double tap waits for the second", function()
	-- The key, its tap, its hold, the events the tap keeps, those of the hold past the delay.
	local CASES = {
		{ "caps_lock", "a", "none", { key("a") } }, { "caps_lock", "ab", "none", { key("a"), key("b") } },
		{ "caps_lock", "none", "none", { key("caps_lock") } },
		{ "spacebar", "none", "cmd", { key("spacebar") }, { key("left_command") } },
		{ "spacebar", "a", "cmd", { key("a") }, { key("left_command") } },
	}
	for _, case in ipairs(CASES) do
		local key_code, tap, hold = case[1], case[2], case[3]
		helpers.it(key_code .. ": " .. tap .. " / " .. hold, function()
			local manipulators = presses(key_code, tap, hold, "z")
			helpers.assert_eq(#manipulators, 2)
			local first = manipulators[2]
			local down = outputs(first.to, key_code)
			local held = nil
			if case[5] then
				local PAST = "ke_held_" .. key_code .. "_rollover_hold"
				helpers.assert_eq(table.remove(down), set(PAST, 0))
				held = { set(PAST, 1) }
				for _, event in ipairs(case[5]) do held[#held + 1] = event end
			end
			helpers.assert_eq(down, tracked(key_code, {}).to, "nothing is typed at the press")
			helpers.assert_eq(outputs(first.to_delayed_action.to_if_invoked, key_code), case[4], "the wait ends")
			helpers.assert_eq(outputs(first.to_delayed_action.to_if_canceled, key_code), case[4], "another key comes")
			if held then helpers.assert_eq(outputs(first.to_if_held_down, key_code), held) end
		end)
	end
end)

helpers.describe("a press that only holds counts no tap", function()
	helpers.it("Fn under Caps Lock or left Command", function()
		local manipulators = presses("fn", "a", "cmd", "z")
		helpers.assert_eq(#manipulators, 4)
		for index, blocker in ipairs({ "caps_lock", "left_command" }) do
			helpers.assert_eq(manipulators[1 + index],
				tracked("fn", { conditions = { when("ke_held_" .. blocker, 1) }, down = { key("left_command") } }))
		end
		helpers.assert_eq(manipulators[4].to[1], set("ke_held_fn_dance", 1), "the other presses are counted")
	end)

	helpers.it("left Command on the layer another key holds", function()
		helpers.assert_eq(presses("left_command", "backspace", "nav", "z")[2], { type = "basic",
			from = { key_code = "left_command" }, conditions = { when("layer_active", 1) },
			to = { RuleBench.pressed("left_command") }, to_after_key_up = { RuleBench.released("left_command") } })
	end)
end)
