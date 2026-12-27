--- tests/unit/keyboard/engine/generator_deploy/test_generator_deploy_merge_sources.lua

--- ==============================================================================
--- MODULE: Generator Deploy Merge Sources
--- DESCRIPTION:
--- What the merge says of a karabiner.json it cannot read or trust, and the
--- hints of older versions it refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.generator_deploy.world")
local support = World.support
local PATH = World.PATH
local personal_rule = support.personal_rule

--- Merges the current generation with one list of historical hints.
local function refuses_hints(fixture, expected, hints)
	World.refuses_merge(fixture, expected, World.incoming(), PATH, hints)
end

--- A personal rule whose only manipulator was edited.
local function edited(edit)
	local rule = personal_rule("older rule")
	edit(rule, rule.manipulators[1])
	return rule
end

helpers.describe("Merge sources: historical hints", function()
	helpers.it("names the malformed hint", function()
		local whole = personal_rule("whole")
		local cases = {
			{ "legacy rule fingerprints must be a dense array", { named = whole } },
			{ "legacy rule fingerprint 2 must have a non-empty description", { whole, "text" } },
			{ "legacy rule fingerprint 1 must have a non-empty description", { personal_rule(5) } },
			{ "legacy rule fingerprint 1 must have a non-empty description", { personal_rule("") } },
			{ "legacy rule fingerprint 1 must be untagged",
				{ support.managed_rule(support.OLD_TOKEN_A, "normal", "tagged") } },
			{ "legacy rule fingerprint 2 must contain manipulators",
				{ whole, edited(function(rule) rule.manipulators = nil end) } },
			{ "legacy rule fingerprint 1 must contain manipulators",
				{ edited(function(rule) rule.manipulators = {} end) } },
			{ "legacy rule fingerprint 1 manipulator 2 is malformed",
				{ edited(function(rule) rule.manipulators[2] = "text" end) } },
			{ "legacy rule fingerprint 1 manipulator 1 is malformed",
				{ edited(function(_, manipulator) manipulator.conditions = { named = {} } end) } },
			{ "legacy rule fingerprint 1 manipulator 1 contains a managed condition",
				{ edited(function(_, manipulator) manipulator.conditions = { {}, "text" } end) } },
			{ "legacy rule fingerprint 1 manipulator 1 contains a managed condition",
				{ edited(function(_, manipulator)
					manipulator.conditions = { { type = "device_if", name = support.MODE_NAME } }
				end) } },
			{ "legacy rule fingerprint 2 contains managed variable '" .. support.MODE_NAME
				.. "' at legacy_rules[2].manipulators.1.to.1.set_variable",
				{ whole, edited(function(_, manipulator)
					manipulator.to = { { set_variable = { name = support.MODE_NAME, value = 1 } } }
				end) } },
		}
		World.run(function(fixture)
			World.install(fixture, World.personal())
			for _, case in ipairs(cases) do refuses_hints(fixture, case[1], case[2]) end
		end)
	end)

	helpers.it("accepts bare historical variables, and counts the hints without removing a rule", function()
		World.run(function(fixture)
			local hint = edited(function(_, manipulator)
				manipulator.conditions = { { type = "variable_if", name = "ke_held_right_command", value = 1 } }
			end)
			World.install(fixture, World.personal({ hint }))
			local merged, reason = fixture.Generator.merge_into_existing_config(World.incoming(), PATH, { hint })
			helpers.assert_nil(reason)
			helpers.assert_eq(merged.profiles[1].complex_modifications.rules[1], hint)
			helpers.assert_eq(fixture.lines("debug"), {
				"Merged 1 managed rule(s) with 1 validated non-owning legacy hint(s) into selected profile 1 "
					.. "without changing personal settings.",
			})
		end)
	end)
end)

helpers.describe("Merge sources: the user's file", function()
	helpers.it("says why the file could not be read", function()
		local unreadable = "existing karabiner.json could not be read: "
		local cases = {
			{ unreadable .. "Permission denied", nil, "error", "Permission denied" },
			{ unreadable .. "error", nil, "error" },
			{ unreadable .. "invalid read result" },
			{ unreadable .. "stale", "{}", "stale" },
			{ unreadable .. "ok", nil, "ok" },
		}
		World.run(function(fixture)
			for _, case in ipairs(cases) do
				fixture.replace(fixture.files, "read_with_status", function() return case[2], case[3], case[4] end)
				World.refuses_merge(fixture, case[1], World.incoming(), PATH)
			end
			fixture.replace(fixture.files, "read_with_status", function() error("disk gone", 0) end)
			World.refuses_merge(fixture, "existing karabiner.json read raised: disk gone", World.incoming(), PATH)
		end)
	end)

	helpers.it("refuses a file that is not a configuration", function()
		local cases = {
			{ "{ broken", "existing karabiner.json is not valid JSON" },
			{ "5", "existing karabiner.json is not valid JSON" },
			{ "{}", "existing config must contain profiles" },
			{ '{"profiles":[{"selected":true},{"selected":true}]}',
				"existing config must contain exactly one selected profile, found 2" },
			{ '{"profiles":[{"selected":true},{"complex_modifications":4}]}',
				"existing profile 2 complex_modifications must be a table" },
			{ '{"profiles":[{"selected":true,"complex_modifications":{"rules":{"mine":{}}}}]}',
				"existing profile 1 complex_modifications.rules must be a table" },
			{ '{"profiles":[{"selected":true,"complex_modifications":{"rules":4}}]}',
				"existing profile 1 complex_modifications.rules must be a table" },
		}
		World.run(function(fixture)
			for _, case in ipairs(cases) do
				fixture.file_data[PATH] = case[1]
				local reason = case[2]
				local merged, answer = fixture.Generator.merge_into_existing_config(World.incoming(), PATH)
				helpers.assert_nil(merged)
				helpers.assert_eq(answer, reason)
				local errors = fixture.lines("error")
				helpers.assert_eq(errors[#errors], "Merge aborted: " .. reason .. ".")
				helpers.assert_eq(fixture.file_data[PATH], case[1])
			end
		end)
	end)
end)
