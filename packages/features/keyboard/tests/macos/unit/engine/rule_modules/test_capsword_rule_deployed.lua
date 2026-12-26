--- tests/unit/keyboard/engine/rule_modules/test_capsword_rule_deployed.lua

--- ==============================================================================
--- MODULE: The CapsWord Rule That Is Deployed
--- DESCRIPTION:
--- Of capsword.json, only what neither the settings nor the key pairs own is
--- deployed: Caps Lock's own exit. The rule stands right behind the pairs.
--- ==============================================================================

local helpers = require("tests.helpers")
local CapsWord = require("keyboard.engine.runtime.capsword_rule")

--- A condition on CapsWord.
local function on(value, type_name, name) return { type = type_name or "variable_if", name = name or "capsword", value = value } end

--- An event that sets a variable.
local function sets(name, value) return { set_variable = { name = name, value = value } } end

helpers.describe("CapsWord rule: what is deployed (capsword-rule-deployed)", function()
	helpers.it("leaves out the exits of the settings and the starts of the pairs, nothing else", function()
		local kept = {
			{ from = { key_code = "caps_lock" }, conditions = { on(1) } },
			{ from = { key_code = "a" } }, { from = { key_code = "a" }, conditions = {} },
			{ from = { key_code = "a" }, conditions = { on(0), on(1, "variable_unless"), on(1, nil, "layer") } },
			{ conditions = { on(1) } }, { from = "a", conditions = { on(1) } },
			{ from = { key_code = "b" }, to = { { key_code = "c" }, sets("capsword", 0), sets("layer", 1) } },
		}
		local left_out = {
			{ from = { key_code = "spacebar" }, conditions = { on(1) } },
			{ from = { any = "pointing_button" }, conditions = { on(0, nil, "layer"), on(1) } },
			{ from = { key_code = "caps_lock" }, to = { { key_code = "c" }, sets("capsword", 1) } },
		}
		local manipulators = {}
		for index, manipulator in ipairs(kept) do manipulators[#manipulators + 1], manipulators[#manipulators + 2] = manipulator, left_out[index] end
		-- A gap would end the list early: the last kept ones follow every exit.
		local source = { description = "CapsWord", manipulators = manipulators }
		local count = #manipulators
		local rule = CapsWord.deployable(source)
		helpers.assert_eq(rule, { description = "CapsWord", manipulators = kept })
		for index, manipulator in ipairs(rule.manipulators) do helpers.assert_true(manipulator == kept[index], "the decoded table itself") end
		helpers.assert_true(rule ~= source and #source.manipulators == count, "the decoded rule stays whole")
		helpers.assert_eq(CapsWord.deployable({ description = "x" }), { description = "x", manipulators = {} })
	end)

	helpers.it("deploys the shipped rule without a start, ended by Caps Lock alone", function()
		local file = assert(io.open(helpers.driver_root() .. "keyboard/data/capsword.json", "r"))
		local shipped = require("core.fs.adapters.json_codec").decode(file:read("*a"))
		file:close()
		local rule = CapsWord.deployable(shipped)
		helpers.assert_true(#rule.manipulators > 0 and #rule.manipulators < #shipped.manipulators)
		for _, manipulator in ipairs(rule.manipulators) do
			for _, condition in ipairs(manipulator.conditions or {}) do
				if condition.name == "capsword" and condition.type == "variable_if" and condition.value == 1 then
					helpers.assert_eq(manipulator.from.key_code, "caps_lock")
				end
			end
		end
	end)
end)

helpers.describe("CapsWord rule: where it stands (capsword-rule-deployed)", function()
	local rule, pair, last_pair, other = { "capsword" }, { "pair" }, { "last pair" }, { "other" }

	helpers.it("moves right behind the last pair", function()
		local rules = { rule, pair, other, last_pair, other }
		CapsWord.place_behind_pairs(rules, rule, { [pair] = true, [last_pair] = true })
		helpers.assert_eq(rules, { pair, other, last_pair, rule, other })
	end)

	helpers.it("stays first without a pair, and is no rule at all when it was not built", function()
		local rules = { rule, other }
		CapsWord.place_behind_pairs(rules, rule, {})
		helpers.assert_eq(rules, { rule, other })
		rules = { pair, other }
		CapsWord.place_behind_pairs(rules, nil, { [pair] = true })
		helpers.assert_eq(rules, { pair, other })
	end)

	helpers.it("refuses a list it does not lead", function()
		local ok, err = pcall(CapsWord.place_behind_pairs, { other, rule }, rule, {})
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "the CapsWord rule must be built first")
	end)
end)
