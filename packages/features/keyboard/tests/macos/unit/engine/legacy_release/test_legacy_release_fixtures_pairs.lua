--- tests/unit/keyboard/engine/legacy_release/test_legacy_release_fixtures_pairs.lua

--- ==============================================================================
--- MODULE: One Pair Bound Every Way In the Older Releases
--- DESCRIPTION:
--- Whatever a pair of keys was bound to, every release deployed the same graph
--- each time it replayed the same settings, and another one for another binding.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Releases = require("keyboard.engine.runtime.legacy_release_fixtures")
local Replay   = require("tests.unit.keyboard.engine.legacy_release.release_world")

local STRICT = { key_down_order = "strict", key_up_when = "all" }

-- name, the pair's slots, its declared options and modifiers, how many rules it has.
local PAIRS = {
	{ "nothing", {}, STRICT, nil, 0 },
	{ "a tap alone", { tap = "escape" }, STRICT, nil, 1 },
	{ "a hold alone", { hold = "open" }, STRICT, nil, 1 },
	{ "one action for both", { tap = "tab", hold = "tab" }, STRICT, nil, 1 },
	{ "a tap and a hold", { tap = "escape", hold = "open" }, STRICT, nil, 1 },
	{ "actions that are gone", { tap = "gone", hold = "gone", combo = "gone" }, STRICT, nil, 0 },
	{ "a tap with a condition", { tap = "guarded" }, STRICT, nil, 1 },
	{ "a chord alone", { combo = "open" }, STRICT, nil, 1 },
	{ "another chord", { combo = "tab" }, { key_down_order = "strict" }, nil, 1 },
	{ "a chord with its own modifier", { combo = "open" }, nil, { mandatory = { "left_shift" } }, 1 },
	{ "everything", { tap = "escape", hold = "open", combo = "tab" }, STRICT, { optional = { "fn" } }, 2 },
}

--- The graphs of every release for one row of PAIRS.
--- @param row table One of PAIRS.
--- @param symmetric boolean Whether both halves of a pair are one.
--- @return table[] built See release_world.every_release().
local function replay(row, symmetric)
	local state, context = Replay.state(), Replay.context()
	state.mod_combos_config.Pair = row[2]
	state.tap_hold_config.spacebar = { hold = "open" }
	local from = context.mod_combos[1].from
	from.simultaneous_options, from.modifiers = row[3], row[4]
	return Replay.every_release(state, symmetric, context)
end

helpers.describe("a pair bound every way in the older releases", function()
	for index, row in ipairs(PAIRS) do
		helpers.it("deployed " .. row[1], function()
			local bare = Replay.every_release({ tap_hold_config = {}, mod_combos_config = {} }, false)
			for _, symmetric in ipairs({ false, true }) do
				local again, other = replay(row, symmetric), replay(PAIRS[index % #PAIRS + 1], symmetric)
				for position, built in ipairs(replay(row, symmetric)) do
					helpers.assert_eq(#built.rules - #bare[position].rules, row[5], built.id)
					Replay.typed_on(built.rules, "slash")
					helpers.assert_true(Releases.graph_equal(built.rules, again[position].rules), built.id)
					helpers.assert_eq(Releases.graph_equal(built.rules, other[position].rules), false, built.id)
				end
			end
		end)
	end
end)

helpers.describe("the script-control rules beside a pair", function()
	helpers.it("are recognized with and without a pause, and nothing else is", function()
		local context = Replay.context()
		for _, reader in ipairs({ "script_control_rule_sets", "paused_rule_sets" }) do
			for _, set in ipairs(Releases[reader](context)) do
				for _, rule in ipairs(set.rules) do
					Replay.typed_on(built.rules, "slash")
					helpers.assert_true(Releases.is_exact_release_control_rule(rule, context), rule.description)
				end
			end
		end
		helpers.assert_eq(Releases.is_exact_release_control_rule(replay(PAIRS[2], false)[1].rules[2], context), false)
		helpers.assert_eq(select(2, Releases.build_normal_candidate("v1", Replay.state(), false, context)),
			"unknown legacy release fixture: v1")
		helpers.assert_true(Releases.selects_sticky_companions("sticky_hyper"))
		helpers.assert_true(Releases.selects_sticky_companions("hyper"))
	end)
end)
