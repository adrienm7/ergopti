--- tests/unit/keyboard/engine/generator_rules/test_generator_rules_tap_hold.lua

--- ==============================================================================
--- MODULE: The Rule of One Tap-Hold Key
--- DESCRIPTION:
--- The manipulator Karabiner is given for each pair of a tap and a hold: what
--- goes out at the press, on a short press alone, past the delay and at the
--- release. A second table holds what older releases deployed for the same
--- settings, which proves a graph theirs before it is removed.
--- ==============================================================================

local helpers = require("tests.helpers")
local RuleBench = require("tests.unit.keyboard.engine.generator_rules.rule_bench")
local action, key, set, when, unless = RuleBench.action, RuleBench.key, RuleBench.set, RuleBench.when, RuleBench.unless
local tracked, judged = RuleBench.tracked, RuleBench.judged
local ALONE, HELD, DELAYED = RuleBench.ALONE, RuleBench.HELD, RuleBench.DELAYED
local COMMAND, HOLDS, LAYER = RuleBench.COMMAND, RuleBench.HOLDS, RuleBench.LAYER

local ACTIONS = {
	action("esc", { key("escape") }),
	action("a_then_b", { key("a"), key("b") }),
	action("caps", { key("caps_lock") }),
	action("space", { key("spacebar") }),
	action("copy", { key("c", "left_command") }),
	action("shift", { key("left_shift") }),
	action("cmd", { key("left_command") }),
	action("same_as_cmd", { key("left_command") }),
	action("nav", { set("layer_active", 1) }, { karabiner_to_after_key_up = { set("layer_active", 0) } }),
	action("backspace", { key("delete_or_backspace") }),
}

--- The rules of one key: what is deployed and what older releases deployed.
--- @return table deployed Its manipulators, table historical, string description
local function rule_of(key_code, tap, hold, binding)
	local cfg = { tap = tap, hold = hold }
	for name, value in pairs(binding or {}) do cfg[name] = value end
	local rules, historical = RuleBench.new():rules({ actions = ACTIONS, keys = { RuleBench.key_def(key_code) },
		taps = { [key_code] = cfg } })
	helpers.assert_eq(#rules, 1)
	return rules[1].manipulators, historical[4].manipulators, rules[1].description
end

helpers.describe("the rule of a tap and a hold", function()
	-- Key, tap, hold, what is deployed, what older releases deployed (nil: the same shape).
	local OFF_LAYER = { unless("layer_active", 1) }
	local CASES = {
		{ "tab", "esc", "none", tracked, { down = { key("escape") } } },
		{ "tab", "a_then_b", "none", tracked, { down = { key("a"), key("b") } } },
		{ "caps_lock", "none", "shift", judged, { down = { key("left_shift") }, alone = { key("caps_lock") } } },
		{ "tab", "esc", "shift", judged, { down = { key("left_shift") }, alone = { key("escape") } } },
		{ "tab", "a_then_b", "shift", judged, { down = { key("left_shift") }, alone = { key("a"), key("b") } } },
		{ "tab", "same_as_cmd", "cmd", tracked, { down = { HOLDS, key("left_command") } },
			{ down = { key("left_command") } } },
		{ "caps_lock", "none", "caps", tracked, { down = { key("caps_lock") } } },
		{ "tab", "copy", "none", tracked, { down = { COMMAND, key("c", "left_command") } },
			{ down = { key("c", "left_command") } } },
		{ "tab", "copy", "cmd", judged,
			{ down = { HOLDS, key("left_command") }, alone = { COMMAND, key("c", "left_command") } },
			{ down = { key("left_command") }, alone = { key("c", "left_command") } } },
		{ "tab", "esc", "nav", judged,
			{ conditions = OFF_LAYER, down = { LAYER, set("layer_active", 1) }, alone = { key("escape") },
				up = { key("f19"), set("layer_active", 0) } },
			{ conditions = OFF_LAYER, down = { key("f20"), set("layer_active", 1) }, alone = { key("escape") },
				up = { set("layer_active", 0) } } },
		{ "tab", "nav", "none", tracked,
			{ down = { LAYER, set("layer_active", 1) }, up = { key("f19"), set("layer_active", 0) } },
			{ down = { key("f20"), set("layer_active", 1) }, up = { set("layer_active", 0) } } },
	}
	for _, case in ipairs(CASES) do
		local key_code, tap, hold, shape, now, before = case[1], case[2], case[3], case[4], case[5], case[6]
		helpers.it(key_code .. ": " .. tap .. " / " .. hold, function()
			local deployed, historical, description = rule_of(key_code, tap, hold)
			helpers.assert_eq(deployed, { shape(key_code, now) })
			helpers.assert_eq(historical, { tracked(key_code, before or now) })
			helpers.assert_eq(description, "[" .. key_code .. "]: <" .. tap .. "> (tap) / <" .. hold .. "> (hold)")
		end)
	end

	helpers.it("a key with neither only tells it is held, and stays itself", function()
		local deployed, historical, description = rule_of("tab", "none", "none")
		local expected = { { type = "basic", from = { key_code = "tab" }, to = { set("ke_held_tab", 1), key("tab") },
			to_after_key_up = { set("ke_held_tab", 0) } } }
		helpers.assert_eq(deployed, expected)
		helpers.assert_eq(historical, expected)
		helpers.assert_eq(description, "[tab]: passthrough (variable tracked)")
	end)

	helpers.it("a delay of the key's own replaces the global one, down to one millisecond", function()
		for _, ms in ipairs({ 1, 350 }) do
			local case = { down = { key("left_shift") }, alone = { key("escape") }, ms = ms }
			local deployed, historical = rule_of("tab", "esc", "shift", { timeout_ms = ms })
			helpers.assert_eq(deployed, { judged("tab", case) })
			helpers.assert_eq(historical, { tracked("tab", case) })
		end
	end)
end)

helpers.describe("a hand modifier with a tap and no hold stays that modifier", function()
	for _, key_code in ipairs({ "left_shift", "left_control", "right_shift", "right_command" }) do
		helpers.it(key_code, function()
			local deployed, historical, description = rule_of(key_code, "esc", "none")
			local case = { down = { key(key_code) }, alone = { key("escape") } }
			helpers.assert_eq(deployed, { judged(key_code, case) })
			helpers.assert_eq(historical, { tracked(key_code, case) })
			helpers.assert_eq(description, "[" .. key_code .. "]: <esc> (tap) / <none> (hold)")
		end)
	end
	for _, key_code in ipairs({ "right_control", "left_option", "right_option" }) do
		helpers.it("but not " .. key_code, function()
			helpers.assert_eq(rule_of(key_code, "esc", "none"), { tracked(key_code, { down = { key("escape") } }) })
		end)
	end

	helpers.it("left alone when its hold is another one", function()
		helpers.assert_eq(rule_of("left_shift", "esc", "caps"),
			{ judged("left_shift", { down = { key("caps_lock") }, alone = { key("escape") } }) })
	end)

	helpers.it("left alone when it has no tap", function()
		helpers.assert_eq(rule_of("left_shift", "none", "none")[1].to, { set("ke_held_left_shift", 1), key("left_shift") })
	end)
end)

helpers.describe("the space bar, a key of the flow of text", function()
	--- The expected rollover manipulator: its tap when the next key cancels it.
	local function rolled(holds, up)
		local built = tracked("spacebar", { down = { set("ke_held_spacebar_rollover_hold", 0) },
			alone = { key("spacebar") }, up = up })
		local canceled = key("spacebar")
		canceled.conditions = { when("ke_held_spacebar", 1) }
		built.to_delayed_action = { to_if_canceled = { canceled } }
		built.to_if_held_down = { set("ke_held_spacebar_rollover_hold", 1) }
		for _, event in ipairs(holds) do built.to_if_held_down[#built.to_if_held_down + 1] = event end
		built.to_after_key_up[#built.to_after_key_up + 1] = set("ke_held_spacebar_rollover_hold", 0)
		built.parameters = { [ALONE] = 200, [HELD] = 200, [DELAYED] = 200 }
		return built
	end

	for _, tap in ipairs({ "none", "space" }) do
		helpers.it("holds past its delay, " .. tap .. " on its tap", function()
			local deployed, historical = rule_of("spacebar", tap, "cmd")
			helpers.assert_eq(deployed, { rolled({ HOLDS, key("left_command") }) })
			helpers.assert_eq(historical,
				{ tracked("spacebar", { down = { key("left_command") }, alone = { key("spacebar") } }) })
		end)
	end

	helpers.it("leaves the layer only when its hold entered it", function()
		local expected = rolled({ LAYER, set("layer_active", 1) }, {
			{ key_code = "f19", conditions = { when("ke_held_spacebar_rollover_hold", 1) } },
			set("layer_active", 0, when("ke_held_spacebar_rollover_hold", 1)),
		})
		expected.conditions = { unless("layer_active", 1) }
		helpers.assert_eq(rule_of("spacebar", "none", "nav"), { expected })
	end)

	helpers.it("is an ordinary key with another tap, or a hold that is itself", function()
		helpers.assert_eq(rule_of("spacebar", "esc", "shift"),
			{ judged("spacebar", { down = { key("left_shift") }, alone = { key("escape") } }) })
		helpers.assert_eq(rule_of("spacebar", "space", "space"), { tracked("spacebar", { down = { key("spacebar") } }) })
	end)
end)
