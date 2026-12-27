--- tests/unit/keyboard/engine/generator_legacy/test_generator_legacy_signatures.lua

--- ==============================================================================
--- MODULE: Generator Legacy Signatures
--- DESCRIPTION:
--- An untagged rule that carries a trace of an old release without a complete
--- block around it: the merge refuses, names every such rule and its traces, and
--- find_legacy_signature_conflicts lists the same ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local Profile = require("tests.unit.keyboard.engine.generator_legacy.legacy_profile")
local World = Profile.World
local personal_rule = World.support.personal_rule

local REMEDY = ". No personal configuration was modified; rename the personal signature if the rule is "
	.. "user-owned, or remove stale " .. World.PRODUCT .. " rules, then regenerate"
local VARIABLE = "uses a ke_held_* variable"
local LOG = "references karabiner_kc.log in a shell command"

--- A personal rule sending one event.
local function sending(title, event)
	local rule = personal_rule(title)
	rule.manipulators[1].to = { event }
	return rule
end

--- Every rule with a trace, and the reasons given for it.
local function traced(context)
	local control = Profile.block(Profile.V107, context)[2]
	local both = sending("both", { shell_command = "echo a >> /x/karabiner_kc.log" })
	both.manipulators[1].conditions = { { type = "variable_if", name = "ke_held_fn", value = 1 } }
	return {
		{ context.static_anchors.capsword, { "matches the historical CapsWord anchor" } },
		{ context.static_anchors.layer_keys, { "matches the historical layer-key anchor" } },
		{ context.static_anchors.combos, { "matches the historical combo anchor" } },
		{ control, { "matches a historical script-control rule", VARIABLE } },
		{ Profile.paused_block()[2], { "matches a historical script-control rule" } },
		{ sending("sets", { set_variable = { name = "ke_held_fn", value = 1 } }), { VARIABLE } },
		{ sending("logs", { shell_command = "cat /x/karabiner_kc.log" }), { LOG } },
		{ sending("bare", { shell_command = "karabiner_kc.log" }), { LOG } },
		{ both, { VARIABLE, LOG } },
	}
end

helpers.describe("Legacy signatures", function()
	helpers.it("lists each traced rule with its place and its reasons", function()
		World.run(function(fixture)
			local context = Profile.context()
			local rules, expected = { personal_rule("mine") }, {}
			for index, case in ipairs(traced(context)) do
				rules[index + 1] = case[1]
				expected[index] = { profile_index = 1, rule_index = index + 1,
					description = case[1].description, reasons = case[2] }
			end
			local conflicts, reason = fixture.Generator.find_legacy_signature_conflicts(Profile.profile(rules), context)
			helpers.assert_nil(reason)
			helpers.assert_eq(conflicts, expected)
		end)
	end)

	helpers.it("finds nothing in rules that only resemble one", function()
		World.run(function(fixture)
			local unnamed = sending("unnamed", { set_variable = { name = "ke_held_fn", value = 1 } })
			unnamed.description = nil
			local conflicts = fixture.Generator.find_legacy_signature_conflicts(Profile.profile({
				personal_rule("CapsWord"), unnamed, "text",
				sending("inside", { set_variable = { name = "my_ke_held_fn", value = 1 } }),
				sending("number", { set_variable = { name = 5, value = 1 } }),
				sending("pattern", { shell_command = "cat /x/karabiner_kcXlog" }),
				sending("command", { shell_command = 5 }),
				World.support.managed_rule(World.support.OLD_TOKEN_A, "normal", "old"),
			}), Profile.context())
			helpers.assert_eq(conflicts, {})
		end)
	end)

	helpers.it("reads a rule that contains itself once", function()
		World.run(function(fixture)
			local rule = sending("loop", { set_variable = { name = "ke_held_fn", value = 1 } })
			rule.manipulators[1].owner = rule
			local conflicts = fixture.Generator.find_legacy_signature_conflicts(Profile.profile({ rule }), Profile.context())
			helpers.assert_eq(#conflicts, 1)
			helpers.assert_eq(conflicts[1].reasons, { VARIABLE })
		end)
	end)

end)

helpers.describe("Legacy signatures: the refusal", function()
	helpers.it("says in one line which rules are refused, and hands the same list as data", function()
		World.run(function(fixture)
			local variable = sending("old variable", { set_variable = { name = "ke_held_fn", value = 1 } })
			local log = sending("old log", { shell_command = "cat /x/karabiner_kc.log" })
			local document = Profile.profile({ variable })
			local merged, reason, refusal = Profile.merge(fixture, document, Profile.context())
			helpers.assert_nil(merged)
			helpers.assert_eq(reason, "1 ambiguous legacy " .. World.PRODUCT .. " rule: profile 1 rule 1 ('old variable'): "
				.. VARIABLE .. REMEDY)
			helpers.assert_eq(fixture.lines("error"), { "Merge aborted: " .. reason .. "." })
			helpers.assert_eq(refusal, { kind = "legacy_conflicts", count = 1, descriptions = { "old variable" },
				conflicts = { { profile_index = 1, rule_index = 1, description = "old variable" } } })

			local both = sending("both", { shell_command = "cat /x/karabiner_kc.log" })
			both.manipulators[1].conditions = { { type = "variable_if", name = "ke_held_fn", value = 1 } }
			document.profiles[2] = { name = "Work", complex_modifications = { rules = { personal_rule("w"), log, both } } }
			merged, reason, refusal = Profile.merge(fixture, document, Profile.context())
			helpers.assert_nil(merged)
			helpers.assert_eq(reason, "3 ambiguous legacy " .. World.PRODUCT .. " rules: profile 1 rule 1 ('old variable'): "
				.. VARIABLE .. "; profile 2 rule 2 ('old log'): " .. LOG .. "; profile 2 rule 3 ('both'): "
				.. VARIABLE .. ", " .. LOG .. REMEDY)
			helpers.assert_eq(refusal.count, 3)
			helpers.assert_eq(refusal.descriptions, { "old variable", "old log", "both" })
			helpers.assert_eq(refusal.conflicts[3], { profile_index = 2, rule_index = 3, description = "both" })
		end)
	end)

	helpers.it("says why a file cannot be listed", function()
		World.run(function(fixture)
			local function find(document, context)
				return { n = 2, fixture.Generator.find_legacy_signature_conflicts(document, context) }
			end
			local file = World.personal()
			helpers.assert_eq(find(file, nil), { n = 2, nil, "legacy migration context must be a table" })
			helpers.assert_eq(find({ profiles = {} }, Profile.context()),
				{ n = 2, nil, "existing config must contain profiles" })
			local broken = Profile.context()
			broken.shared_dir = ""
			helpers.assert_eq(find(file, broken),
				{ n = 2, nil, "legacy migration context requires a shared data directory" })
			helpers.assert_eq(file, World.personal(), "listing never edits the document")
		end)
	end)
end)
