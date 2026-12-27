--- tests/unit/keyboard/engine/generator_legacy/test_generator_legacy_context.lua

--- ==============================================================================
--- MODULE: Generator Legacy Context
--- DESCRIPTION:
--- The catalogue an old block is proven with: each way it can be incomplete is
--- refused by name before any rule is judged, and a file without an untagged rule
--- never asks for it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Profile = require("tests.unit.keyboard.engine.generator_legacy.legacy_profile")
local World = Profile.World
local personal_rule = World.support.personal_rule

--- Each defect of the context and the reason given.
local DEFECTS = {
	{ "legacy migration context requires a shared data directory", function(context) context.shared_dir = nil end },
	{ "legacy migration context requires a shared data directory", function(context) context.shared_dir = "" end },
	{ "legacy migration context requires a non-canonical combo set", function(context) context.non_canonical = nil end },
	{ "legacy migration context requires three script-control slots",
		function(context) context.script_control_slots = { first = {}, second = {}, third = {} } end },
	{ "legacy migration context requires three script-control slots",
		function(context) context.script_control_slots[3] = nil end },
	{ "legacy migration context requires three script-control slots",
		function(context) context.script_control_slots[4] = context.script_control_slots[1] end },
	{ "legacy migration context requires the historical physical-key log path",
		function(context) context.physical_log_path = nil end },
	{ "legacy migration context requires the historical physical-key log path",
		function(context) context.physical_log_path = "" end },
	{ "legacy action catalogue must be a dense array", function(context) context.available_actions = nil end },
	{ "legacy action catalogue item 2 lacks a non-empty label",
		function(context) context.available_actions[2] = "text" end },
	{ "legacy action catalogue item 1 lacks a non-empty label",
		function(context) context.available_actions[1].label = nil end },
	{ "legacy tap/hold catalogue must be a dense array", function(context) context.tap_hold_keys = nil end },
	{ "legacy tap/hold catalogue item 2 lacks a non-empty label",
		function(context) context.tap_hold_keys[2].label = "" end },
	{ "legacy tap/hold catalogue has duplicate label 'Left Shift'",
		function(context) context.tap_hold_keys[2].label = "Left Shift" end },
	{ "legacy combo catalogue must be a dense array", function(context) context.mod_combos = nil end },
	{ "legacy combo catalogue has duplicate label 'Pair AB'",
		function(context) context.mod_combos[2].label = "Pair AB" end },
	{ "legacy action catalogue has a missing or duplicate id", function(context) context.available_actions[3].id = nil end },
	{ "legacy action catalogue has a missing or duplicate id", function(context) context.available_actions[3].id = "" end },
	{ "legacy action catalogue has a missing or duplicate id",
		function(context) context.available_actions[3].id = "shift" end },
	{ "legacy combo catalogue has a missing or duplicate id", function(context) context.mod_combos[2].id = nil end },
	{ "legacy combo catalogue has a missing or duplicate id", function(context) context.mod_combos[2].id = "" end },
	{ "legacy combo catalogue has a missing or duplicate id", function(context) context.mod_combos[2].id = "ab" end },
	{ "legacy migration context requires static rule anchors", function(context) context.static_anchors = nil end },
	{ "legacy migration context has incomplete static rule anchors",
		function(context) context.static_anchors.capsword = nil end },
	{ "legacy migration context has incomplete static rule anchors",
		function(context) context.static_anchors.layer_keys = nil end },
	{ "legacy migration context has incomplete static rule anchors",
		function(context) context.static_anchors.combos = nil end },
}

helpers.describe("The legacy context", function()
	helpers.it("is refused by name when something is missing or repeated", function()
		World.run(function(fixture)
			World.install(fixture, World.personal())
			for _, defect in ipairs(DEFECTS) do
				local context = Profile.context()
				defect[2](context)
				World.refuses_merge(fixture, defect[1], World.incoming(), World.PATH, {}, context)
			end
			World.refuses_merge(fixture, "legacy migration context must be a table",
				World.incoming(), World.PATH, {}, "text")
		end)
	end)

	helpers.it("is asked for only when a profile holds an untagged rule", function()
		local tagged = World.support.managed_rule(World.support.OLD_TOKEN_A, "normal", "old")
		World.run(function(fixture)
			local document = Profile.profile({ tagged })
			document.profiles[2] = { name = "Bare" }
			document.profiles[3] = { name = "Timings", complex_modifications = { parameters = { mine = 1 } } }
			document.profiles[4] = { name = "Work", complex_modifications = { rules = { tagged } } }
			local merged, reason = Profile.merge(fixture, document, "text")
			helpers.assert_nil(reason, "every rule carries its owner")
			helpers.assert_eq(Profile.names(merged), { "managed" })
			for _, untagged in ipairs({ personal_rule("mine"), "text" }) do
				document.profiles[4].complex_modifications.rules = { tagged, untagged }
				merged, reason = Profile.merge(fixture, document, "text")
				helpers.assert_nil(merged)
				helpers.assert_eq(reason, "legacy migration context must be a table")
			end
			document.profiles[1].complex_modifications.rules = { personal_rule("mine") }
			helpers.assert_eq(Profile.names((Profile.merge(fixture, document, nil))), { "mine", "managed" },
				"without a context, an untagged rule is the user's")
		end)
	end)

	helpers.it("keeps the user's rules in place when it is complete", function()
		World.run(function(fixture)
			local merged, reason = Profile.merge(fixture, World.personal({ personal_rule("a"), personal_rule("b") }),
				Profile.context())
			helpers.assert_nil(reason)
			helpers.assert_eq(Profile.names(merged), { "a", "b", "managed" })
		end)
	end)
end)
