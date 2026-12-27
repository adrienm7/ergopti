--- tests/unit/keyboard/engine/generator_deploy/test_generator_deploy_merge_result.lua

--- ==============================================================================
--- MODULE: Generator Deploy Merge Result
--- DESCRIPTION:
--- What a merge gives: where the managed rules land, which profiles change, the
--- keyboard type it owns, and whether there is anything to publish.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.generator_deploy.world")
local support = World.support
local TOKEN = support.TOKEN
local PATH = World.PATH
local managed_rule = support.managed_rule
local personal_rule = support.personal_rule
local generated_config = support.generated_config

--- The descriptions of a rules list, without the ownership tag.
local function names(rules)
	local found = {}
	for index, rule in ipairs(rules or {}) do found[index] = rule.description:gsub("^%[.-%] ", "") end
	return found
end

--- Merges one document into the installed file.
local function merge(fixture, existing, incoming)
	local bytes = World.install(fixture, existing)
	local merged, reason, snapshot, changed = fixture.Generator.merge_into_existing_config(incoming, PATH)
	helpers.assert_nil(reason)
	helpers.assert_eq(snapshot, { status = "ok", content = bytes }, "the bytes the publication must still find")
	return merged, changed
end

helpers.describe("Merge result: the managed rules", function()
	local function stale(name) return managed_rule(support.OLD_TOKEN_A, "normal", name) end

	helpers.it("puts the new block where the first stale rule was, or after the user's rules", function()
		local cases = {
			{ {}, { "new", "paused" } },
			{ { personal_rule("a"), personal_rule("b") }, { "a", "b", "new", "paused" } },
			{ { stale("old"), personal_rule("a") }, { "new", "paused", "a" } },
			{ { personal_rule("a"), stale("old"), personal_rule("b"), stale("older"), personal_rule("c") },
				{ "a", "new", "paused", "b", "c" } },
			{ { personal_rule("a"), stale("old") }, { "a", "new", "paused" } },
		}
		World.run(function(fixture)
			for _, case in ipairs(cases) do
				local merged, changed = merge(fixture, World.personal(case[1]), generated_config({
					managed_rule(TOKEN, "normal", "new"), managed_rule(TOKEN, "pause", "paused") }))
				helpers.assert_eq(names(merged.profiles[1].complex_modifications.rules), case[2])
				helpers.assert_eq(changed, true)
			end
		end)
	end)

	helpers.it("removes the managed rules when the new block is empty, and only them", function()
		World.run(function(fixture)
			local merged, changed = merge(fixture,
				World.personal({ stale("old"), personal_rule("a") }), generated_config({}))
			helpers.assert_eq(names(merged.profiles[1].complex_modifications.rules), { "a" })
			helpers.assert_eq(changed, true)
			local kept, kept_changed = merge(fixture, World.personal(), generated_config({}))
			helpers.assert_eq(kept, World.personal())
			helpers.assert_eq(kept_changed, false, "nothing to publish")
		end)
	end)

	helpers.it("creates the rules list of a selected profile that has none", function()
		World.run(function(fixture)
			for _, complex in ipairs({ false, { parameters = { mine = 1 } } }) do
				local existing = { profiles = { { name = "Bare", selected = true, complex_modifications = complex or nil } } }
				local merged, changed = merge(fixture, existing, World.incoming())
				local written = merged.profiles[1].complex_modifications
				helpers.assert_eq(names(written.rules), { "current" })
				helpers.assert_eq(written.parameters, complex and { mine = 1 } or nil)
				helpers.assert_eq(changed, true)
			end
		end)
	end)

	helpers.it("cleans an inactive profile without giving it the new rules", function()
		World.run(function(fixture)
			local existing = World.personal()
			existing.profiles[2] = { name = "Work", complex_modifications = { rules = { stale("old"), personal_rule("w") } } }
			existing.profiles[3] = { name = "Bare" }
			existing.profiles[4] = { name = "Timings", complex_modifications = { parameters = { mine = 1 } } }
			local merged = merge(fixture, existing, World.incoming())
			helpers.assert_eq(names(merged.profiles[1].complex_modifications.rules), { "keep me", "current" })
			helpers.assert_eq(names(merged.profiles[2].complex_modifications.rules), { "w" })
			helpers.assert_eq(merged.profiles[3], { name = "Bare" })
			helpers.assert_eq(merged.profiles[4], existing.profiles[4])
		end)
	end)
end)

helpers.describe("Merge result: the virtual keyboard type", function()
	--- The current generation, asking for one keyboard type.
	local function asking(keyboard)
		local incoming = World.incoming()
		incoming.profiles[1].virtual_hid_keyboard = keyboard
		return incoming
	end

	--- A file that already holds the managed rules, with its own virtual keyboard.
	local function deployed(keyboard)
		local existing = World.personal({ managed_rule(TOKEN, "normal", "current") })
		existing.profiles[1].virtual_hid_keyboard = keyboard
		return existing
	end

	helpers.it("writes only its own field, and only when it differs", function()
		local cases = {
			{ { keyboard_type_v2 = "iso" }, { keyboard_type_v2 = "ansi", country_code = 3 },
				{ keyboard_type_v2 = "iso", country_code = 3 }, true },
			{ { keyboard_type_v2 = "ansi" }, nil, { keyboard_type_v2 = "ansi" }, true },
			{ { keyboard_type_v2 = "ansi" }, { keyboard_type_v2 = "ansi", country_code = 3 },
				{ keyboard_type_v2 = "ansi", country_code = 3 }, false },
			{ {}, { keyboard_type_v2 = "jis" }, { keyboard_type_v2 = "jis" }, false },
			{ nil, { keyboard_type_v2 = "jis" }, { keyboard_type_v2 = "jis" }, false },
			{ nil, nil, nil, false },
			{ {}, 7, 7, false },
		}
		World.run(function(fixture)
			for index = 1, 7 do
				local case = cases[index]
				local merged, changed = merge(fixture, deployed(case[2]), asking(case[1]))
				helpers.assert_eq(merged.profiles[1].virtual_hid_keyboard, case[3], "case " .. index)
				helpers.assert_eq(changed, case[4], "case " .. index)
			end
		end)
	end)

	helpers.it("refuses an unknown type, and a setting it cannot edit", function()
		World.run(function(fixture)
			World.install(fixture, deployed(nil))
			local merged, reason = fixture.Generator.merge_into_existing_config(asking({ keyboard_type_v2 = "jis" }), PATH)
			helpers.assert_nil(merged)
			helpers.assert_eq(reason, "generated virtual keyboard convention must be ansi or iso")
			World.install(fixture, deployed("jis"))
			merged, reason = fixture.Generator.merge_into_existing_config(asking({ keyboard_type_v2 = "iso" }), PATH)
			helpers.assert_nil(merged)
			helpers.assert_eq(reason, "existing virtual keyboard settings are not an object")
		end)
	end)
end)
