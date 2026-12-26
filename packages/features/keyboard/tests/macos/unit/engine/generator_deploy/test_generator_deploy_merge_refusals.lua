--- tests/unit/keyboard/engine/generator_deploy/test_generator_deploy_merge_refusals.lua

--- ==============================================================================
--- MODULE: Generator Deploy Merge Refusals
--- DESCRIPTION:
--- Every input the merge refuses, with the reason the user and the log read,
--- and the user's karabiner.json left as it was.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.generator_deploy.world")
local LeaseContract = require("keyboard.adapters.karabiner.lease_contract")
local support = World.support
local TOKEN = support.TOKEN
local PATH = World.PATH
local managed_rule = support.managed_rule
local personal_rule = support.personal_rule
local generated_config = support.generated_config

--- A document with the given profiles.
local function profiles(...)
	return { profiles = { ... } }
end

helpers.describe("Merge refusals: the generated document", function()
	helpers.it("refuses an output path that is not a name", function()
		World.run(function(fixture)
			for _, path in ipairs({ false, 5, "" }) do
				World.refuses_merge(fixture, "karabiner output path must be a non-empty string",
					World.incoming(), path)
			end
			helpers.assert_eq(fixture.file_reads, {}, "nothing is read without a path")
		end)
	end)

	helpers.it("refuses a document without exactly one selected profile", function()
		local on, off = { selected = true }, { selected = false }
		local cases = {
			{ "text", "generated config must be a table" },
			{ {}, "generated config must contain profiles" },
			{ profiles(), "generated config must contain profiles" },
			{ { profiles = { main = on } }, "generated config must contain profiles" },
			{ profiles(on, 7), "generated profile 2 must be a table" },
			{ profiles(off, off), "generated config must contain exactly one selected profile, found 0" },
			{ profiles({ selected = 1 }), "generated config must contain exactly one selected profile, found 0" },
			{ profiles(on, off, on), "generated config must contain exactly one selected profile, found 2" },
		}
		World.run(function(fixture)
			World.install(fixture, World.personal())
			for _, case in ipairs(cases) do World.refuses_merge(fixture, case[2], case[1], PATH) end
		end)
	end)

	helpers.it("refuses a selected profile without a rules list", function()
		World.run(function(fixture)
			for _, complex in ipairs({ false, 5, {}, { rules = "none" } }) do
				World.refuses_merge(fixture,
					"generated selected profile must contain complex_modifications.rules",
					profiles({ selected = true, complex_modifications = complex or nil }), PATH)
			end
		end)
	end)
end)

--- Refuses one list of generated rules for the given reason.
local function refuses_rules(fixture, expected, rules)
	World.refuses_merge(fixture, expected, generated_config(rules), PATH)
end

--- A managed rule whose only manipulator was edited.
local function edited(edit, mode)
	local rule = managed_rule(TOKEN, mode or "normal", "current")
	edit(rule.manipulators[1], rule)
	return rule
end

helpers.describe("Merge refusals: a generated rule", function()
	helpers.it("names the malformed rule and what it lacks", function()
		local whole = managed_rule(TOKEN, "normal", "whole")
		local cases = {
			{ "generated managed rules must be a dense array", { named = whole } },
			{ "generated rule 2 must be a table", { whole, "text" } },
			{ "generated rule 2 lacks an exact managed tag", { whole, personal_rule("mine") } },
			{ "generated managed rules must use one generation token",
				{ whole, managed_rule(support.OLD_TOKEN_A, "normal", "older") } },
			{ "generated rule 1 must contain manipulators",
				{ edited(function(_, rule) rule.manipulators = nil end) } },
			{ "generated rule 2 must contain manipulators",
				{ whole, edited(function(_, rule) rule.manipulators = {} end) } },
			{ "generated rule 1 manipulator 2 lacks managed conditions",
				{ edited(function(_, rule) rule.manipulators[2] = "text" end) } },
			{ "generated rule 1 manipulator 1 lacks managed conditions",
				{ edited(function(manipulator) manipulator.conditions = nil end) } },
			{ "generated rule 1 manipulator 1 lacks managed conditions",
				{ edited(function(manipulator) manipulator.conditions = { named = {} } end) } },
			{ "generated rule 1 manipulator 1 contains an invalid condition",
				{ edited(function(manipulator) manipulator.conditions[3] = "text" end) } },
		}
		World.run(function(fixture)
			World.install(fixture, World.personal())
			for _, case in ipairs(cases) do refuses_rules(fixture, case[1], case[2]) end
		end)
	end)
end)

helpers.describe("Merge refusals: a generated condition", function()
	local mode, revoked = support.MODE_NAME, support.REVOKED_NAME
	local FOREIGN = "generated rule 1 manipulator 1 contains a foreign managed condition"
	local INCONSISTENT = "generated rule 1 manipulator 1 has inconsistent managed conditions"

	--- Adds one condition to a rule of the given mode.
	local function with_condition(name, value, kind, rule_mode)
		return { edited(function(manipulator)
			table.insert(manipulator.conditions, { type = kind or "variable_if", name = name, value = value })
		end, rule_mode) }
	end

	helpers.it("refuses a condition of another generation or mode", function()
		World.run(function(fixture)
			for _, case in ipairs({
				{ mode, 2 }, { mode, 0 }, { mode, 1, "variable_unless" }, { mode, 1, nil, "pause" },
				{ revoked, 1 }, { revoked, 0, "variable_unless" },
				{ LeaseContract.mode_variable_name(support.OLD_TOKEN_A), 1 },
				{ LeaseContract.revoked_variable_name(support.OLD_TOKEN_A), 0 },
			}) do
				refuses_rules(fixture, FOREIGN, with_condition(case[1], case[2], case[3], case[4]))
			end
			refuses_rules(fixture, "generated rule 1 manipulator 1 contains a foreign runtime condition",
				with_condition(LeaseContract.runtime_variable_name("capsword", support.OLD_TOKEN_A), 1))
		end)
	end)

	helpers.it("refuses a gate that is missing or repeated", function()
		World.run(function(fixture)
			refuses_rules(fixture, INCONSISTENT, with_condition(mode, 1))
			refuses_rules(fixture, INCONSISTENT, with_condition(mode, 2, nil, "pause"))
			refuses_rules(fixture, INCONSISTENT, with_condition(revoked, 0))
			for position = 1, 2 do
				refuses_rules(fixture, INCONSISTENT,
					{ edited(function(manipulator) table.remove(manipulator.conditions, position) end) })
			end
		end)
	end)

	helpers.it("refuses a runtime variable without its generation, saying where it is", function()
		World.run(function(fixture)
			refuses_rules(fixture, "generated rule 2 manipulator 1: rules.to.1.set_variable retains bare "
				.. "Ergopti runtime variable 'capsword'", {
				managed_rule(TOKEN, "normal", "whole"),
				edited(function(manipulator)
					manipulator.to = { { set_variable = { name = "capsword", value = 1 } } }
				end),
			})
		end)
	end)

	helpers.it("accepts both modes, the runtime variables of the generation and a stock variable", function()
		World.run(function(fixture)
			local rules = with_condition(LeaseContract.runtime_variable_name("capsword", TOKEN), 1)
			rules[2] = managed_rule(TOKEN, "pause", "paused")
			table.insert(rules[2].manipulators[1].conditions,
				{ type = "variable_if", name = "system.use_fkeys_as_standard_function_keys", value = true })
			local document = generated_config(rules)
			local merged, reason, snapshot, changed = fixture.Generator.merge_into_existing_config(document, PATH)
			helpers.assert_nil(reason)
			helpers.assert_true(merged == document, "without a file, the generated document is the whole file")
			helpers.assert_eq(snapshot, { status = "absent" })
			helpers.assert_eq(changed, true)
			helpers.assert_eq(fixture.lines("error"), {})
			helpers.assert_eq(fixture.lines("debug"),
				{ "No existing karabiner.json — using generated managed config unchanged." })
		end)
	end)
end)
