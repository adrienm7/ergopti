--- tests/unit/keyboard/engine/generator_rules/test_generator_rules_pair_order.lua

--- ==============================================================================
--- MODULE: Two Pairs Sharing Their Second Key
--- DESCRIPTION:
--- With two first keys held, the pair of the one held earliest runs, whatever
--- the order of the rules: each first key remembers which rivals were down
--- before it. A first key without a rival remembers nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Model = require("tests.support.karabiner_model")
local RuleBench = require("tests.unit.keyboard.engine.generator_rules.rule_bench")
local action, key, set, when, unless = RuleBench.action, RuleBench.key, RuleBench.set, RuleBench.when, RuleBench.unless

local ACTIONS = { action("x", { key("x") }), action("y", { key("y") }), action("z", { key("z") }),
	action("guarded", { key("g") }, { karabiner_rule_conditions = {
		{ type = "frontmost_application_if", bundle_identifiers = { "org.example" } } } }) }

--- The request of a few pairs over keys that keep their own function.
--- @param pairs_wanted table { first key, second key, tap } in rule order.
local function request(pairs_wanted, keys)
	local definitions, slots, key_defs = {}, {}, {}
	for index, pair in ipairs(pairs_wanted) do
		definitions[index] = RuleBench.pair_def("pair" .. index, pair[1], pair[2])
		slots["pair" .. index] = { tap = pair[3], combo = pair[4] }
	end
	for index, key_code in ipairs(keys) do key_defs[index] = RuleBench.key_def(key_code) end
	return { actions = ACTIONS, keys = key_defs, pairs = definitions, slots = slots }
end

--- The variable telling `first` was already down when `later` went down.
local function before(first, later) return "ke_before_" .. first .. "_" .. later end

--- The condition of one pair, its rivals refused.
local function gates(first, ...)
	local conditions = { when("ke_held_" .. first, 1) }
	for _, rival in ipairs({ ... }) do conditions[#conditions + 1] = unless(before(rival, first), 1) end
	return conditions
end

helpers.describe("the rules of pairs sharing their second key", function()
	helpers.it("two rivals each remember the other, the third key nothing", function()
		local rules = RuleBench.new():rules(request(
			{ { "caps_lock", "q", "x" }, { "escape", "q", "y" }, { "tab", "w", "z" } }, { "caps_lock", "escape", "tab" }))
		helpers.assert_eq(rules[1].manipulators[1].conditions, gates("caps_lock", "escape"))
		helpers.assert_eq(rules[2].manipulators[1].conditions, gates("escape", "caps_lock"))
		helpers.assert_eq(rules[3].manipulators[1].conditions, gates("tab"))
		local function remembering(own, rival)
			return { { type = "basic", from = { key_code = own },
				to = { set("ke_held_" .. own, 1), set(before(rival, own), 0),
					set(before(rival, own), 1, when("ke_held_" .. rival, 1)), key(own) },
				to_after_key_up = { set("ke_held_" .. own, 0), set(before(rival, own), 0), set(before(own, rival), 0) } } }
		end
		helpers.assert_eq(rules[4].manipulators, remembering("caps_lock", "escape"))
		helpers.assert_eq(rules[5].manipulators, remembering("escape", "caps_lock"))
		helpers.assert_eq(rules[6].manipulators, { { type = "basic", from = { key_code = "tab" },
			to = { set("ke_held_tab", 1), key("tab") }, to_after_key_up = { set("ke_held_tab", 0) } } })
	end)

	helpers.it("three rivals are refused in the order of their names", function()
		local rules = RuleBench.new():rules(request(
			{ { "tab", "q", "x" }, { "escape", "q", "y" }, { "caps_lock", "q", "z" } }, { "tab" }))
		helpers.assert_eq(rules[1].manipulators[1].conditions, gates("tab", "caps_lock", "escape"))
		helpers.assert_eq(rules[2].manipulators[1].conditions, gates("escape", "caps_lock", "tab"))
		helpers.assert_eq(rules[3].manipulators[1].conditions, gates("caps_lock", "escape", "tab"))
		helpers.assert_eq(rules[4].manipulators[1].to, { set("ke_held_tab", 1),
			set(before("caps_lock", "tab"), 0), set(before("caps_lock", "tab"), 1, when("ke_held_caps_lock", 1)),
			set(before("escape", "tab"), 0), set(before("escape", "tab"), 1, when("ke_held_escape", 1)), key("tab") })
		helpers.assert_eq(rules[4].manipulators[1].to_after_key_up, { set("ke_held_tab", 0),
			set(before("caps_lock", "tab"), 0), set(before("tab", "caps_lock"), 0),
			set(before("escape", "tab"), 0), set(before("tab", "escape"), 0) })
	end)

	helpers.it("a rival of one pair only is refused by that pair only", function()
		local rules = RuleBench.new():rules(request(
			{ { "caps_lock", "q", "x" }, { "escape", "q", "y" }, { "caps_lock", "w", "z" } }, {}))
		helpers.assert_eq(rules[1].manipulators[1].conditions, gates("caps_lock", "escape"))
		helpers.assert_eq(rules[3].manipulators[1].conditions, gates("caps_lock"))
	end)
end)

helpers.describe("the conditions of a pair beside its rivals'", function()
	helpers.it("a pair keeps the conditions of its action, before its rivals'", function()
		local rules = RuleBench.new():rules(request({ { "caps_lock", "q", "guarded" }, { "escape", "q", "y" } }, {}))
		helpers.assert_eq(rules[1].manipulators[1].conditions, { when("ke_held_caps_lock", 1),
			{ type = "frontmost_application_if", bundle_identifiers = { "org.example" } },
			unless(before("escape", "caps_lock"), 1) })
	end)

	helpers.it("a pair rebuilt for one keyboard keeps its rivals, after its keyboard", function()
		local wanted = request({ { "caps_lock", "q", "x" }, { "escape", "q", "y" } }, { "caps_lock", "escape" })
		wanted.actions = { ACTIONS[1], ACTIONS[2], action("shift", { key("left_shift") }), action("cmd", { key("left_command") }) }
		wanted.taps = { caps_lock = { hold = "cmd" } }
		wanted.state = { keyboards_apart = { ["046d_c31c"] = {
			keys = { caps_lock = { hold = "shift" } }, definitions = {}, chords = {} } } }
		local found = {}
		for _, rule in ipairs(RuleBench.new():rules(wanted)) do
			if rule.description:find("(pair1)", 1, true) then found[#found + 1] = rule.manipulators[1] end
		end
		helpers.assert_eq(#found, 2)
		helpers.assert_eq(found[1].from.modifiers.mandatory, { "left_shift" })
		local apart = gates("caps_lock", "escape")
		table.insert(apart, 1, { type = "device_if",
			identifiers = { { is_keyboard = true, vendor_id = 0x046d, product_id = 0xc31c } } })
		helpers.assert_eq(found[1].conditions, apart)
		helpers.assert_eq(found[2].conditions, gates("caps_lock", "escape"))
	end)

	helpers.it("a chord beside rivals keeps reading both keys at once", function()
		local rules = RuleBench.new():rules(request(
			{ { "caps_lock", "q", "x" }, { "escape", "q", "y" }, { "tab", "w", nil, "z" } }, {}))
		helpers.assert_eq(#rules, 3)
		for _, manipulator in ipairs(rules[3].manipulators) do helpers.assert_nil(manipulator.conditions) end
	end)

	helpers.it("a chord, which reads both keys at once, has no rival", function()
		local rules = RuleBench.new():rules(request(
			{ { "caps_lock", "q", nil, "x" }, { "escape", "q", nil, "y" } }, { "caps_lock" }))
		for index = 1, 2 do
			for _, manipulator in ipairs(rules[index].manipulators) do helpers.assert_nil(manipulator.conditions) end
		end
		helpers.assert_eq(#rules[3].manipulators[1].to, 2)
	end)
end)

helpers.describe("two first keys held before the second", function()
	--- What the second key types after the given presses and releases.
	local function typed(rules, steps)
		local engine = Model.new(rules, { variables = { [RuleBench.MODE_NAME] = 1 } })
		for _, step in ipairs(steps) do
			if step:sub(1, 1) == "-" then engine:up(step:sub(2), false) else engine:down(step) end
		end
		engine:clear()
		engine:down("q")
		return engine:emissions()[1].key_code
	end

	helpers.it("run the pair of the one held earliest, in either rule order", function()
		local CAPS, ESCAPE = { "caps_lock", "q", "x" }, { "escape", "q", "y" }
		for _, order in ipairs({ { CAPS, ESCAPE }, { ESCAPE, CAPS } }) do
			local rules = RuleBench.new():deployed(request(order, { "caps_lock", "escape" }))
			helpers.assert_eq(typed(rules, { "caps_lock" }), "x")
			helpers.assert_eq(typed(rules, { "escape" }), "y")
			helpers.assert_eq(typed(rules, { "caps_lock", "escape" }), "x")
			helpers.assert_eq(typed(rules, { "escape", "caps_lock" }), "y")
			helpers.assert_eq(typed(rules, { "caps_lock", "escape", "-caps_lock" }), "y", "the earliest came up")
			helpers.assert_eq(typed(rules, { "caps_lock", "escape", "-caps_lock", "caps_lock" }), "y", "and went down again")
			helpers.assert_eq(typed(rules, { "caps_lock", "escape", "-escape" }), "x")
		end
	end)
end)
