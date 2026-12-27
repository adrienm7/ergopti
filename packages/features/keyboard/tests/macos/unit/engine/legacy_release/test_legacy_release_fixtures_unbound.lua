--- tests/unit/keyboard/engine/legacy_release/test_legacy_release_fixtures_unbound.lua

--- ==============================================================================
--- MODULE: What an Unbound Key or Pair Had in an Older Release
--- DESCRIPTION:
--- A key or a pair the user never bound took the empty action, never another
--- one of the catalogue, and unbinding one leaves every other rule as it was.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Releases = require("keyboard.engine.runtime.legacy_release_fixtures")
local Replay   = require("tests.unit.keyboard.engine.legacy_release.release_world")

--- The descriptions of a release's rules, without the script-control ones.
--- @param rules table Rules.
--- @return table descriptions
local function names(rules)
	local found = {}
	for _, rule in ipairs(rules) do
		local text = rule.description
		if text:sub(1, 14) ~= "Script control" then found[#found + 1] = text end
	end
	return found
end

helpers.describe("an unbound key or pair of an older release", function()
	helpers.it("had the empty action, never a nameless one", function()
		for _, built in ipairs(Replay.every_release({ tap_hold_config = {}, mod_combos_config = {} }, false)) do
			helpers.assert_eq(names(built.rules), { "CapsWord", "Old layer", "Remaps",
				"Command: passthrough (variable tracked)", "Tab key: passthrough (variable tracked)",
				"Space: passthrough (variable tracked)" }, built.id)
		end
	end)

	helpers.it("consumed no modifier for a first key without a hold", function()
		local state = { tap_hold_config = {}, mod_combos_config = { Pair = { tap = "escape" } } }
		for _, built in ipairs(Replay.every_release(state, false)) do
			helpers.assert_eq(built.rules[2].description,
				"Pair (left_command→tab): Escape (tap) / Nothing (hold) [var-based]", built.id)
			helpers.assert_eq(built.rules[2].manipulators[1].from.modifiers, { optional = { "any" } }, built.id)
		end
	end)

	helpers.it("ran the hold at once for a pair without a tap", function()
		local state = { tap_hold_config = {}, mod_combos_config = { Pair = { hold = "open" } } }
		for _, built in ipairs(Replay.every_release(state, false)) do
			local pair = built.rules[2]
			helpers.assert_eq(pair.description, "Pair (left_command→tab): Nothing (tap) / Open (hold) [var-based]", built.id)
			helpers.assert_nil(pair.manipulators[1].to_if_alone, built.id)
			helpers.assert_eq(#pair.manipulators[1].to, 1, built.id)
			helpers.assert_eq(#pair.manipulators[1].to_after_key_up, 1, built.id)
		end
	end)

	helpers.it("lost its chord to the other half, without taking a nameless one", function()
		local context = Replay.context()
		context.non_canonical.Pair = true
		local state = { tap_hold_config = {}, mod_combos_config = { Pair = { combo = "open" } } }
		for _, built in ipairs(Replay.every_release(state, true, context)) do
			helpers.assert_eq(names(built.rules)[2], "Old layer", built.id)
		end
	end)

	helpers.it("left every other rule as it was", function()
		local bound = Replay.every_release(Replay.state(), false)
		local state = Replay.state()
		state.tap_hold_config.tab = nil
		for index, built in ipairs(Replay.every_release(state, false)) do
			local before = bound[index].rules
			helpers.assert_eq(#built.rules, #before, built.id)
			for position, rule in ipairs(built.rules) do
				local same = Releases.graph_equal(rule, before[position])
				helpers.assert_eq(same, position ~= #before - 1, built.id .. ": " .. rule.description)
			end
		end
	end)
end)
