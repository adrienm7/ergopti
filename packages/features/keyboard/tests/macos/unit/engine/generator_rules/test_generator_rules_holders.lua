--- tests/unit/keyboard/engine/generator_rules/test_generator_rules_holders.lua

--- ==============================================================================
--- MODULE: What a Key Keeps Down for Its Pairs
--- DESCRIPTION:
--- The first key of a pair or of a chord may hold a modifier: its own, or the
--- one its hold gives it. The pair's output must not carry it, and a chord must
--- not lose it.
--- ==============================================================================

local helpers = require("tests.helpers")
local RuleBench = require("tests.unit.keyboard.engine.generator_rules.rule_bench")
local action, key, set, when = RuleBench.action, RuleBench.key, RuleBench.set, RuleBench.when

local ACTIONS = { action("x", { key("x") }), action("esc", { key("escape") }), action("cmd", { key("left_command") }) }

--- The first rule of a pair whose first key has the given binding.
local function pair_rule(first, binding, slots)
	return RuleBench.new():rules({ actions = ACTIONS, keys = { RuleBench.key_def(first) }, taps = { [first] = binding },
		pairs = { RuleBench.pair_def("pair", first, "q") }, slots = { pair = slots } })[1]
end

helpers.describe("a pair takes the modifier its first key holds", function()
	-- The first key, its binding, the modifier it holds.
	local CASES = {
		{ "left_shift", {}, "left_shift" }, { "fn", {}, "fn" }, { "caps_lock", {}, nil },
		{ "right_option", { tap = "esc" }, nil }, { "caps_lock", { tap = "esc" }, nil },
		{ "caps_lock", { hold = "cmd" }, "left_command" }, { "right_option", { tap = "esc", hold = "cmd" }, "left_command" },
		{ "left_shift", { hold = "x" }, nil },
	}
	for index, case in ipairs(CASES) do
		helpers.it("case " .. index .. ": " .. case[1] .. " holds " .. tostring(case[3]), function()
			local function manipulator(modifiers)
				return { type = "basic", from = { key_code = "q", modifiers = modifiers },
					conditions = { when("ke_held_" .. case[1], 1) }, to = { key("x") } }
			end
			local expected = { manipulator({ optional = { "any" } }) }
			if case[3] then
				table.insert(expected, 1, manipulator({ mandatory = { case[3] }, optional = { "any" } }))
			end
			helpers.assert_eq(pair_rule(case[1], case[2], { tap = "x" }).manipulators, expected)
		end)
	end
end)

helpers.describe("a chord typing a key leaves its first key what it holds", function()
	helpers.it("each of the eight modifier keys stays that modifier", function()
		for _, first in ipairs({ "left_shift", "right_shift", "left_control", "right_control", "left_option",
			"right_option", "left_command", "right_command" }) do
			local manipulator = pair_rule(first, {}, { combo = "x" }).manipulators[1]
			helpers.assert_eq(manipulator.to, { set("ke_held_" .. first, 1), key("x"), key(first) })
			helpers.assert_eq(manipulator.from.simultaneous_options.key_up_when, "all")
		end
	end)

	helpers.it("another key lets the chord's own key repeat", function()
		for first, binding in pairs({ fn = {}, caps_lock = { hold = "cmd" } }) do
			local manipulator = pair_rule(first, binding, { combo = "x" }).manipulators[1]
			helpers.assert_eq(manipulator.to, { set("ke_held_" .. first, 1), key("x") })
			helpers.assert_nil(manipulator.from.simultaneous_options.key_up_when)
		end
	end)
end)

helpers.describe("building the rules again", function()
	--- Bytes kept after a full collection.
	local function memory()
		collectgarbage("collect")
		collectgarbage("collect")
		return collectgarbage("count") * 1024
	end

	-- Keys whose manipulators the generator remembers something about.
	for key_code, binding in pairs({ left_command = { tap = "backspace", hold = "cmd" }, fn = { tap = "esc", hold = "cmd" } }) do
		helpers.it("keeps nothing of the rules built before: " .. key_code, function()
			local bench = RuleBench.new()
			local request = { actions = { ACTIONS[2], ACTIONS[3], action("backspace", { key("delete_or_backspace") }) },
				keys = { RuleBench.key_def(key_code) }, taps = { [key_code] = binding } }
			local function build_many()
				for _ = 1, 40 do bench:build(request) end
				for index = #bench.lines, 1, -1 do bench.lines[index] = nil end
			end
			build_many()
			local before = memory()
			build_many()
			helpers.assert_true(memory() - before < 20000, "40 builds kept " .. (memory() - before) .. " bytes")
		end)
	end
end)
