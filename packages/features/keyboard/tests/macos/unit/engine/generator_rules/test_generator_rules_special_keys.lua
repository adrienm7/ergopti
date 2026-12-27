--- tests/unit/keyboard/engine/generator_rules/test_generator_rules_special_keys.lua

--- ==============================================================================
--- MODULE: Tap-Hold Keys With Rules of Their Own
--- DESCRIPTION:
--- The keys whose rule reads the other keys held: left Command deleting like the
--- Windows left Alt, Fn standing down under Caps Lock or left Command, and the
--- one-shot Shift of right Option and left Command. The order of the
--- manipulators matters: Karabiner runs the first that matches.
--- ==============================================================================

local helpers = require("tests.helpers")
local RuleBench = require("tests.unit.keyboard.engine.generator_rules.rule_bench")
local action, key, set, when, unless = RuleBench.action, RuleBench.key, RuleBench.set, RuleBench.when, RuleBench.unless
local tracked, judged = RuleBench.tracked, RuleBench.judged

local STICKY = { sticky_modifier = { left_shift = "toggle" } }

local ACTIONS = {
	action("esc", { key("escape") }),
	action("cmd", { key("left_command") }),
	action("nav", { set("layer_active", 1) }, { karabiner_to_after_key_up = { set("layer_active", 0) } }),
	action("backspace", { key("delete_or_backspace") }),
	action("sticky_shift", { STICKY }),
}

--- The rule of one key, in the plain form Karabiner gets when nothing hears the
--- driver's signals, and what older releases deployed.
--- @return table manipulators, table historical
local function rule_of(key_code, tap, hold, others, heard)
	local taps = { [key_code] = { tap = tap, hold = hold } }
	for id, binding in pairs(others or {}) do taps[id] = binding end
	local rules, historical = RuleBench.new():rules({ actions = ACTIONS, keys = { RuleBench.key_def(key_code) },
		taps = taps, state = { control_signals_heard = heard or false } })
	helpers.assert_eq(#rules, 1)
	return rules[1].manipulators, historical[4].manipulators
end

helpers.describe("left Command tapping Backspace deletes by the modifiers held", function()
	--- The manipulators of the key, the first ones for the flags they require.
	--- @param variants table { mandatory flags, tap, whether under the one-shot key }
	local function expected(variants, shape, case)
		local list = {}
		for _, variant in ipairs(variants) do
			local own = RuleBench.copy_of(case)
			own.alone, own.down = shape == judged and { variant[2] } or nil, own.down or { variant[2] }
			if variant[3] then
				own.conditions = own.conditions or {}
				own.conditions[#own.conditions + 1] = when("ke_held_right_option", 1)
			end
			local built = shape("left_command", own)
			if variant[1] ~= "plain" then built.from.modifiers = { mandatory = variant[1], optional = { "any" } } end
			list[#list + 1] = built
		end
		return list
	end

	local WORD_FORWARD, FORWARD = key("delete_forward", "option"), key("delete_forward")
	local WORD_BACK, BACK = key("delete_or_backspace", "option"), key("delete_or_backspace")
	local ALONE_KEY = { { { "control", "shift" }, WORD_FORWARD }, { { "shift" }, FORWARD }, { { "control" }, WORD_BACK },
		{ "plain", BACK } }
	local UNDER_ONE_SHOT = { { { "control", "shift" }, WORD_FORWARD }, { { "control" }, WORD_FORWARD, true },
		{ { "shift" }, FORWARD, true }, { nil, FORWARD, true }, { { "shift" }, FORWARD }, { { "control" }, WORD_BACK },
		{ "plain", BACK } }

	helpers.it("at its press without a hold", function()
		local manipulators, historical = rule_of("left_command", "backspace", "none")
		helpers.assert_eq(manipulators, expected(ALONE_KEY, tracked, {}))
		helpers.assert_eq(historical, { tracked("left_command", { down = { BACK } }) })
	end)

	helpers.it("on a short press with a hold", function()
		local manipulators, historical = rule_of("left_command", "backspace", "cmd")
		helpers.assert_eq(manipulators, expected(ALONE_KEY, judged, { down = { key("left_command") } }))
		helpers.assert_eq(historical, { tracked("left_command", { down = { key("left_command") }, alone = { BACK } }) })
	end)

	helpers.it("forward too under right Option when that key taps the one-shot Shift", function()
		helpers.assert_eq(rule_of("left_command", "backspace", "none", { right_option = { tap = "sticky_shift" } }),
			expected(UNDER_ONE_SHOT, tracked, {}))
		helpers.assert_eq(rule_of("left_command", "backspace", "none", { right_option = { tap = "esc" } }),
			expected(ALONE_KEY, tracked, {}))
	end)

	helpers.it("nothing on the layer another key holds: the press is only logged", function()
		local OFF_LAYER = unless("layer_active", 1)
		local swallowed = { type = "basic", from = { key_code = "left_command" }, conditions = { when("layer_active", 1) },
			to = { RuleBench.pressed("left_command") }, to_after_key_up = { RuleBench.released("left_command") } }
		local list = expected(UNDER_ONE_SHOT, judged,
			{ conditions = { OFF_LAYER }, down = { set("layer_active", 1) }, up = { set("layer_active", 0) } })
		table.insert(list, 1, swallowed)
		helpers.assert_eq(rule_of("left_command", "backspace", "nav", { right_option = { tap = "sticky_shift" } }), list)
	end)

	helpers.it("neither another tap nor another key", function()
		local case = { conditions = { unless("layer_active", 1) }, down = { set("layer_active", 1) },
			up = { set("layer_active", 0) } }
		case.alone = { key("escape") }
		helpers.assert_eq(rule_of("left_command", "esc", "nav"), { judged("left_command", case) })
		case.alone = { BACK }
		helpers.assert_eq(rule_of("caps_lock", "backspace", "nav"), { judged("caps_lock", case) })
	end)
end)

helpers.describe("Fn taps nothing under Caps Lock or left Command", function()
	--- The three manipulators: the two that only hold, then the whole key.
	local function expected(case)
		local list = {}
		for _, blocker in ipairs({ "caps_lock", "left_command" }) do
			local own = RuleBench.copy_of(case)
			own.alone, own.conditions = nil, own.conditions or {}
			own.conditions[#own.conditions + 1] = when("ke_held_" .. blocker, 1)
			list[#list + 1] = tracked("fn", own)
		end
		list[3] = judged("fn", case)
		return list
	end

	helpers.it("with a tap, the key itself on its hold", function()
		helpers.assert_eq(rule_of("fn", "esc", "none"), expected({ down = { key("fn") }, alone = { key("escape") } }))
	end)

	helpers.it("with a hold, itself on its tap", function()
		helpers.assert_eq(rule_of("fn", "none", "cmd"), expected({ down = { key("left_command") }, alone = { key("fn") } }))
	end)

	helpers.it("with the layer on its hold", function()
		helpers.assert_eq(rule_of("fn", "esc", "nav"), expected({ conditions = { unless("layer_active", 1) },
			down = { set("layer_active", 1) }, up = { set("layer_active", 0) }, alone = { key("escape") } }))
	end)

	helpers.it("and has one manipulator when it taps nothing", function()
		helpers.assert_eq(#rule_of("fn", "cmd", "cmd"), 1)
		helpers.assert_eq(#rule_of("fn", "none", "none"), 1)
		helpers.assert_eq(#rule_of("caps_lock", "esc", "cmd"), 1)
	end)
end)

helpers.describe("the one-shot Shift of a key without a hold", function()
	-- Whether the driver hears its signals, the event that arms the one-shot.
	for heard, armed in pairs({ [false] = STICKY, [true] = RuleBench.ONE_SHOT }) do
		local suffix = heard and ", heard by the driver" or ", left to Karabiner"

		helpers.it("right Option arms it on a short press and holds Shift past the delay" .. suffix, function()
			local manipulators, historical = rule_of("right_option", "sticky_shift", "none", nil, heard)
			local expected = judged("right_option", { alone = { armed } })
			expected.to_if_held_down = { key("left_shift") }
			expected.parameters[RuleBench.HELD] = RuleBench.TAP_MS
			helpers.assert_eq(manipulators, { expected })
			helpers.assert_eq(historical, { tracked("right_option", { down = { STICKY } }) })
		end)

		helpers.it("left Command arms it and holds Shift at once, but under another key" .. suffix, function()
			local manipulators, historical = rule_of("left_command", "sticky_shift", "none", nil, heard)
			local expected = {}
			for _, blocker in ipairs({ "right_option", "caps_lock", "left_shift", "fn" }) do
				expected[#expected + 1] = tracked("left_command", { conditions = { when("ke_held_" .. blocker, 1) } })
			end
			expected[5] = tracked("left_command", { down = { armed, key("left_shift") } })
			helpers.assert_eq(manipulators, expected)
			helpers.assert_eq(historical, { tracked("left_command", { down = { STICKY } }) })
		end)

		helpers.it("another key only arms it, at its press" .. suffix, function()
			helpers.assert_eq(rule_of("caps_lock", "sticky_shift", "none", nil, heard),
				{ tracked("caps_lock", { down = { armed } }) })
		end)
	end

	helpers.it("is an ordinary tap with a hold", function()
		for _, key_code in ipairs({ "right_option", "left_command" }) do
			helpers.assert_eq(rule_of(key_code, "sticky_shift", "cmd"),
				{ judged(key_code, { down = { key("left_command") }, alone = { STICKY } }) })
		end
	end)
end)
