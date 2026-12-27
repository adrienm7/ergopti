--- tests/unit/keyboard/engine/generator_rules/test_generator_rules_markers.lua

--- ==============================================================================
--- MODULE: Which Outputs a Tap-Hold Announces
--- DESCRIPTION:
--- The driver forgets the word being typed after a shortcut, not after a
--- letter. A tap-hold key therefore announces a tap that is a command and a
--- hold that presses Ctrl, Cmd or Option; a held modifier key pressed alone
--- also has a longer time to tap.
--- ==============================================================================

local helpers = require("tests.helpers")
local RuleBench = require("tests.unit.keyboard.engine.generator_rules.rule_bench")
local action, key, set = RuleBench.action, RuleBench.key, RuleBench.set

--- The rule of one key and the bench that built it.
local function build(key_code, tap, hold, state, binding)
	local bench = RuleBench.new()
	local cfg = { tap = tap and "tap", hold = hold and "hold" }
	for name, value in pairs(binding or {}) do cfg[name] = value end
	local rules = bench:rules({ actions = { action("tap", tap or {}), action("hold", hold or {}) },
		keys = { RuleBench.key_def(key_code) }, taps = { [key_code] = cfg }, state = state })
	return rules[1].manipulators, bench
end

helpers.describe("a tap announces a command", function()
	-- The tap's events, whether it is a command.
	local CASES = {
		{ { key("c", "left_command") }, true }, { { key("c", "right_control") }, true }, { { key("c", "option") }, true },
		{ { key("c", "control") }, true }, { { key("c", "command") }, true },
		{ { key("a"), key("c", "left_shift", "command") }, true },
		{ { key("c") }, false }, { { key("c", "left_shift") }, false }, { { key("c", "fn") }, false },
		{ { set("capsword", 2) }, false }, { { { key_code = "c", modifiers = "command" } }, false },
		{ { { key_code = "c", modifiers = { 7, "shift" } } }, false },
		{ { { key_code = "c", modifiers = { 7, "command" } } }, true },
	}
	for index, case in ipairs(CASES) do
		helpers.it("tap " .. index .. ": " .. tostring(case[2]), function()
			local expected = RuleBench.copy_of(case[1])
			if case[2] then table.insert(expected, 1, RuleBench.COMMAND) end
			table.insert(expected, 1, RuleBench.pressed("caps_lock"))
			table.insert(expected, 1, set("ke_held_caps_lock", 1))
			helpers.assert_eq(build("caps_lock", case[1])[1].to, expected)
		end)
	end
end)

helpers.describe("a hold announces the modifier of a shortcut", function()
	-- The key, the hold's events, whether it presses Ctrl, Cmd or Option of its own.
	local CASES = {
		{ "caps_lock", { key("left_command") }, true }, { "caps_lock", { key("right_control") }, true },
		{ "caps_lock", { key("left_option") }, true }, { "caps_lock", { key("left_shift") }, false },
		{ "caps_lock", { key("fn") }, false }, { "caps_lock", { key("a") }, false },
		{ "caps_lock", { key("left_shift", "left_command") }, true }, { "caps_lock", { key("a", "option") }, true },
		{ "caps_lock", { key("a", "command") }, true }, { "caps_lock", { key("a", "control") }, true },
		{ "caps_lock", { key("left_shift", "right_shift") }, false },
		{ "caps_lock", { key("a"), key("left_command") }, true },
		{ "caps_lock", { { key_code = "a", modifiers = { 7, "control" } } }, true },
		{ "caps_lock", { { key_code = "a", modifiers = "control" } }, false },
		{ "caps_lock", { set("capsword", 2) }, false },
		-- A key outside the modifier keys whose name reads like one of them.
		{ "caps_lock", { key("mission_control") }, false },
		-- A key held as itself is the keyboard's own modifier.
		{ "left_control", { key("left_control") }, false }, { "left_control", { key("left_command") }, true },
		{ "left_control", { key("left_control"), key("left_shift") }, true },
		{ "left_control", { key("left_control", "left_command") }, true },
	}
	for index, case in ipairs(CASES) do
		helpers.it("hold " .. index .. " of " .. case[1] .. ": " .. tostring(case[3]), function()
			local expected = { set("ke_held_" .. case[1] .. "_tap_min", 0), set("ke_held_" .. case[1], 1),
				RuleBench.pressed(case[1]) }
			if case[3] then expected[#expected + 1] = RuleBench.HOLDS end
			for _, event in ipairs(case[2]) do expected[#expected + 1] = event end
			helpers.assert_eq(build(case[1], { key("escape") }, case[2])[1].to, expected)
		end)
	end
end)

helpers.describe("the time a modifier key pressed alone has to tap", function()
	local WINDOW = { lone_modifier_tap_max_ms = 900 }
	local ESC, CMD, SHIFT = { key("escape") }, { key("left_command") }, { key("left_shift") }
	-- What the key is, the key, its tap, its hold, the delay deployed.
	local CASES = {
		{ "a key holding a modifier", "caps_lock", ESC, CMD, 900 },
		{ "a key holding two modifiers", "caps_lock", ESC, { key("left_command"), key("left_shift") }, 900 },
		{ "a key holding Fn", "caps_lock", ESC, { key("fn") }, 900 },
		{ "a modifier key with a tap alone", "left_shift", ESC, nil, 900 },
		{ "a key holding a letter", "caps_lock", ESC, { key("a") }, 200 },
		{ "a key holding a modifier, then a letter", "caps_lock", ESC, { key("left_command"), key("a") }, 200 },
		{ "a key with no tap of its own", "left_shift", nil, CMD, 200 },
		{ "a key of the flow of text", "spacebar", ESC, SHIFT, 200 },
	}
	for _, case in ipairs(CASES) do
		helpers.it(case[1] .. ": " .. case[5] .. " ms", function()
			local manipulators, bench = build(case[2], case[3], case[4], WINDOW)
			helpers.assert_eq(manipulators[1].parameters[RuleBench.ALONE], case[5])
			helpers.assert_eq(bench.Generator.last_tap_timeouts(), { [case[2]] = case[5] })
		end)
	end

	helpers.it("a key with a tap and no hold has nothing to wait for", function()
		local manipulators, bench = build("caps_lock", ESC, nil, WINDOW)
		helpers.assert_nil(manipulators[1].parameters)
		helpers.assert_eq(bench.Generator.last_tap_timeouts(), { caps_lock = 200 })
	end)

	helpers.it("a key whose tap sends nothing taps itself, in the ordinary delay", function()
		helpers.assert_eq(build("caps_lock", {}, CMD, WINDOW)[1].parameters[RuleBench.ALONE], 200)
	end)

	helpers.it("the one-shot Shift keeps the ordinary delay", function()
		for id, ms in pairs({ sticky_shift = 200, tap = 900 }) do
			local bench = RuleBench.new()
			bench:rules({ actions = { action(id, ESC), action("hold", CMD) }, keys = { RuleBench.key_def("caps_lock") },
				taps = { caps_lock = { tap = id, hold = "hold" } }, state = WINDOW })
			helpers.assert_eq(bench.Generator.last_tap_timeouts(), { caps_lock = ms })
		end
	end)
end)
