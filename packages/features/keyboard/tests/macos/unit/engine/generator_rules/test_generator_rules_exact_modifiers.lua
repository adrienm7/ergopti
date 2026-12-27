--- tests/unit/keyboard/engine/generator_rules/test_generator_rules_exact_modifiers.lua

--- ==============================================================================
--- MODULE: Outputs Told Apart by Their Modifiers
--- DESCRIPTION:
--- A key whose output the driver tells apart only by its modifiers must go out
--- without those the hand holds, and without toggling Caps Lock. Its
--- manipulator becomes one per hand modifier: which ones, in which order, and
--- what keeps the hand's modifiers down afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local RuleBench = require("tests.unit.keyboard.engine.generator_rules.rule_bench")
local action, key, set, when, copy_of = RuleBench.action, RuleBench.key, RuleBench.set, RuleBench.when, RuleBench.copy_of
local tracked, judged = RuleBench.tracked, RuleBench.judged

local HAND = { "left_shift", "right_shift", "left_control", "right_control", "left_option", "right_option",
	"left_command", "right_command", "fn" }
local ANY = { optional = { "any" } }
-- The last entry that gives the hand its modifiers back: never typed.
local RESTORE = { key_code = "vk_none", conditions = { { type = "expression_if", expression = "0" } } }
local LAYER_ON, LAYER_OFF = set("layer_active", 1), set("layer_active", 0)

local ACTIONS = {
	action("window", { key("f17") }, { exact_modifiers = true }),
	action("not_exact", { key("f17") }, { exact_modifiers = "no" }),
	action("esc", { key("escape") }),
	action("cmd", { key("left_command") }),
	action("caps", { key("caps_lock") }),
	action("sticky_shift", { { sticky_modifier = { left_shift = "toggle" } } }),
	action("backspace", { key("delete_or_backspace") }),
	action("nav", { LAYER_ON }, { karabiner_to_after_key_up = { LAYER_OFF } }),
	action("start", { set("capsword", 1) }),
}

--- The variants of one manipulator, in match order.
--- @param manipulator table Without its from.modifiers.
--- @param own table Modifiers it already claims.
--- @param last table|nil from.modifiers of the last variant, a mandatory "any" when nil.
local function variants(manipulator, own, last)
	local list = {}
	local function add(modifiers)
		local variant = copy_of(manipulator)
		variant.from.modifiers = modifiers
		list[#list + 1] = variant
	end
	add({ mandatory = own[1] and own or nil, optional = { "caps_lock" } })
	for _, flag in ipairs(HAND) do
		local claimed = copy_of(own)
		claimed[#claimed + 1] = flag
		if flag ~= own[1] then add({ mandatory = claimed, optional = { "caps_lock" } }) end
	end
	add(last or { mandatory = { "any" } })
	return list
end

--- The rules of Caps Lock, or another key, that lets any modifier through.
local function rules_of(tap, hold, fields)
	fields = fields or {}
	local key_code = fields.key or "caps_lock"
	local taps = { right_option = fields.right_option }
	taps[key_code] = { tap = tap, hold = hold }
	return RuleBench.new():rules({ actions = ACTIONS,
		keys = { RuleBench.key_def(key_code, { from = { key_code = key_code, modifiers = fields.modifiers or ANY } }) },
		taps = taps, pairs = { RuleBench.pair_def("pair", key_code, "q") },
		slots = { pair = fields.slots or {} } })
end

helpers.describe("a key whose tap is told apart by its modifiers", function()
	helpers.it("without a hold sends it alone, whatever the hand holds", function()
		helpers.assert_eq(rules_of("window", "none")[1].manipulators,
			variants(tracked("caps_lock", { down = { key("f17") } }), {}))
	end)

	helpers.it("gives the hand its modifiers back when its hold is a modifier", function()
		helpers.assert_eq(rules_of("window", "cmd")[1].manipulators, variants(judged("caps_lock",
			{ down = { RuleBench.HOLDS, key("left_command"), RESTORE }, alone = { key("f17") } }), {}))
	end)

	helpers.it("has nothing to give back when its hold is Caps Lock, no modifier key", function()
		helpers.assert_eq(rules_of("window", "caps")[1].manipulators, variants(judged("caps_lock",
			{ down = { key("caps_lock") }, alone = { key("f17") } }), {}))
	end)

	helpers.it("is told apart on its hold too", function()
		helpers.assert_eq(rules_of("esc", "window")[1].manipulators, variants(judged("caps_lock",
			{ down = { key("f17") }, alone = { key("escape") } }), {}))
	end)

	helpers.it("shares nothing between its variants", function()
		local manipulators = rules_of("window", "cmd")[1].manipulators
		local first, second = manipulators[1], manipulators[2]
		first.to[1].set_variable.value, first.to_if_alone[1].key_code = 9, "z"
		helpers.assert_eq(second.to[1].set_variable.value, 0)
		helpers.assert_eq(second.to_if_alone[1].key_code, "f17")
	end)

	helpers.it("stays one manipulator when it is not marked, or lets no hand modifier through", function()
		helpers.assert_eq(#rules_of("not_exact", "cmd")[1].manipulators, 1)
		helpers.assert_eq(#rules_of("esc", "cmd")[1].manipulators, 1)
		for _, modifiers in ipairs({ {}, { optional = { "caps_lock" } }, { optional = { "left_shift", "caps_lock" } },
			{ mandatory = { "any" } } }) do
			helpers.assert_eq(rules_of("window", "cmd", { modifiers = modifiers })[1].manipulators[1].from.modifiers, modifiers)
			helpers.assert_eq(#rules_of("window", "cmd", { modifiers = modifiers })[1].manipulators, 1)
		end
		helpers.assert_eq(#rules_of("window", "cmd", { modifiers = { optional = { "caps_lock", "any" } } })[1].manipulators, 11)
	end)
end)

helpers.describe("a pair whose tap is told apart by its modifiers", function()
	helpers.it("also lifts the modifier its first key holds", function()
		local pair = rules_of("none", "cmd", { slots = { tap = "window" } })[1]
		helpers.assert_eq(pair.manipulators, variants({ type = "basic", from = { key_code = "q" },
			conditions = { when("ke_held_caps_lock", 1) }, to = { key("f17") } }, { "left_command" }))
	end)

	helpers.it("gives nothing back after a hold: its first key's modifier stays lifted", function()
		local pair = rules_of("none", "cmd", { slots = { tap = "window", hold = "cmd" } })[1]
		for _, manipulator in ipairs(pair.manipulators) do
			helpers.assert_eq(manipulator.to, { set("ke_held_q_tap_min", 0), key("left_command") })
		end
		helpers.assert_eq(#pair.manipulators, 10)
	end)
end)

helpers.describe("the driver's own signals lift the hand's modifiers", function()
	helpers.it("the one-shot Shift, which gives them back once its Shift is held", function()
		local expected = judged("right_option", { alone = { RuleBench.ONE_SHOT } })
		expected.to_if_held_down = { key("left_shift"), RESTORE }
		expected.parameters[RuleBench.HELD] = RuleBench.TAP_MS
		helpers.assert_eq(rules_of("sticky_shift", "none", { key = "right_option" })[1].manipulators, variants(expected, {}))
	end)

	helpers.it("the layer's entry", function()
		helpers.assert_eq(rules_of("esc", "nav")[1].manipulators, variants(judged("caps_lock", {
			conditions = { RuleBench.unless("layer_active", 1) }, down = { RuleBench.LAYER, LAYER_ON },
			up = { key("f19"), LAYER_OFF }, alone = { key("escape") } }), {}))
	end)
end)

helpers.describe("a command, a deletion and CapsWord lift the hand's modifiers", function()
	helpers.it("a command's mark, but not a modifier hold's", function()
		local rules = RuleBench.new():rules({ actions = { action("copy", { key("c", "left_command") }), ACTIONS[4] },
			keys = { RuleBench.key_def("caps_lock", { from = { key_code = "caps_lock", modifiers = ANY } }),
				RuleBench.key_def("escape", { from = { key_code = "escape", modifiers = ANY } }) },
			taps = { caps_lock = { tap = "copy" }, escape = { hold = "cmd" } } })
		helpers.assert_eq(rules[1].manipulators,
			variants(tracked("caps_lock", { down = { RuleBench.COMMAND, key("c", "left_command") } }), {}))
		helpers.assert_eq(#rules[2].manipulators, 1)
	end)

	helpers.it("left Command under the one-shot key alone, chosen by no flag, claims them all", function()
		local manipulators = rules_of("backspace", "nav",
			{ key = "left_command", right_option = { tap = "sticky_shift" } })[1].manipulators
		helpers.assert_eq(#manipulators, 1 + 7 * 11)
		local last = manipulators[1 + 4 * 11]
		helpers.assert_eq(last.conditions, { RuleBench.unless("layer_active", 1), when("ke_held_right_option", 1) })
		helpers.assert_eq(last.from.modifiers, { mandatory = { "any" } })
	end)

	helpers.it("left Command's deletions keep the flags they are chosen by", function()
		local manipulators = rules_of("backspace", "nav", { key = "left_command" })[1].manipulators
		local last = {}
		for _, manipulator in ipairs(manipulators) do
			local modifiers = manipulator.from.modifiers
			if modifiers.optional == nil or modifiers.optional[1] == "any" then last[#last + 1] = modifiers end
		end
		helpers.assert_eq(last, { ANY, { mandatory = { "control", "shift" }, optional = { "any" } },
			{ mandatory = { "shift" }, optional = { "any" } }, { mandatory = { "control" }, optional = { "any" } },
			{ mandatory = { "any" } } })
		helpers.assert_eq(#manipulators, 1 + 4 * 11)
	end)

	helpers.it("CapsWord's start and end, each before its variable changes", function()
		local ON = { key_code = "f20", ["repeat"] = false, modifiers = { "left_control", "left_option", "left_shift" } }
		local OFF = { key_code = "f20", ["repeat"] = false, modifiers = { "left_control", "left_option", "left_command" } }
		local bench = RuleBench.new({ ["combos.json"] = { description = "Data", manipulators = {
			{ type = "basic", from = { key_code = "a", modifiers = ANY }, to = { set("capsword", 0), key("b"),
				set("capsword", 1) }, to_after_key_up = { set("capsword", 0) } },
			{ type = "basic", from = { key_code = "b", modifiers = ANY }, to = { set("capsword", 2), set("other", 1) } },
			{ type = "basic", from = { key_code = "c" }, to = { set("capsword", 0), set("capsword", 1) } },
			{ type = "basic", from = { key_code = "d" }, to = { key("a"), set("capsword", 1) } },
		} } })
		local rules, historical = bench:rules({})
		local expected = variants({ type = "basic", from = { key_code = "a" },
			to = { OFF, set("capsword", 0), key("b"), ON, set("capsword", 1) },
			to_after_key_up = { OFF, set("capsword", 0) } }, {})
		expected[#expected + 1] = { type = "basic", from = { key_code = "b", modifiers = ANY },
			to = { set("capsword", 2), set("other", 1) } }
		expected[#expected + 1] = { type = "basic", from = { key_code = "c" },
			to = { OFF, set("capsword", 0), ON, set("capsword", 1) } }
		expected[#expected + 1] = { type = "basic", from = { key_code = "d" }, to = { key("a"), ON, set("capsword", 1) } }
		helpers.assert_eq(rules[1].manipulators, expected)
		helpers.assert_eq(historical[4].manipulators[1].to, { set("capsword", 0), key("b"), set("capsword", 1) },
			"no older release sent them")
	end)
end)

helpers.describe("the sticky modifiers of a tap", function()
	helpers.it("only a one-shot Shift alone becomes a signal: another sticky modifier stays Karabiner's", function()
		local SHIFT, CONTROL = { sticky_modifier = { left_shift = "toggle" } }, { sticky_modifier = { left_control = "toggle" } }
		local cases = {
			{ { SHIFT }, { RuleBench.ONE_SHOT } },
			{ { key("a"), SHIFT, key("b") }, { key("a"), RuleBench.ONE_SHOT, key("b") } },
			{ { CONTROL }, { CONTROL } },
			{ { SHIFT, CONTROL }, { SHIFT, CONTROL } },
			{ { SHIFT, SHIFT }, { SHIFT, SHIFT } },
			{ { { sticky_modifier = { left_shift = "on" } } }, { { sticky_modifier = { left_shift = "on" } } } },
		}
		for _, case in ipairs(cases) do
			local rules = RuleBench.new():rules({ actions = { action("tested", case[1]) },
				keys = { RuleBench.key_def("caps_lock") }, taps = { caps_lock = { tap = "tested" } } })
			helpers.assert_eq(rules[1].manipulators, { tracked("caps_lock", { down = case[2] }) })
		end
	end)
end)
