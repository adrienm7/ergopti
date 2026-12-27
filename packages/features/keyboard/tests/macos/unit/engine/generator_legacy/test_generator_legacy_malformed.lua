--- tests/unit/keyboard/engine/generator_legacy/test_generator_legacy_malformed.lua

--- ==============================================================================
--- MODULE: Generator Legacy Malformed Blocks
--- DESCRIPTION:
--- An old block damaged by hand is not proven ours: the merge refuses it by
--- name and leaves the file, instead of raising in the middle of its reading.
---
--- ROOT CAUSE ENCODED: the last manipulator of a tap-hold rule was read before
--- its type, so a rule whose manipulator was a number or true raised out of the
--- merge and of the list of the rules to clean up.
--- ==============================================================================

local helpers = require("tests.helpers")
local Profile = require("tests.unit.keyboard.engine.generator_legacy.legacy_profile")
local TableUtil = require("core.text.engine.table_util")
local World = Profile.World

local TAPS = { left_shift = { tap = "escape", hold = "shift" }, caps_lock = { tap = "output", hold = "none" } }

--- Replaces every value of a document in turn by one of another kind, runs a
--- check on the damaged document, and puts the value back.
--- @param node table Document, or a part of it.
--- @param path string Where the part stands.
--- @param check function fn(where).
local function each_damage(node, path, check)
	for _, key in ipairs(TableUtil.sorted_keys(node)) do
		local value, where = node[key], path .. "." .. tostring(key)
		for _, damage in ipairs({ 5, { 5 } }) do
			node[key] = damage
			check(where)
		end
		node[key] = value
		if type(value) == "table" then each_damage(value, where, check) end
	end
end

helpers.describe("Legacy blocks: damaged by hand", function()
	helpers.it("refuses a tap-hold rule whose manipulator is no table", function()
		World.run(function(fixture)
			for _, damaged in ipairs({ 5, true, "x" }) do
				local context = Profile.context()
				local block = Profile.block(Profile.V107, context, TAPS)
				block[#block].manipulators = { damaged }
				Profile.stays_ambiguous(fixture, block, context, Profile.timings(), tostring(damaged))
				local conflicts, reason = fixture.Generator.find_legacy_signature_conflicts(
					Profile.profile(block, Profile.timings()), context)
				helpers.assert_nil(reason)
				helpers.assert_true(#conflicts > 0, "the cleanup still lists the block")
			end
		end)
	end)

	helpers.it("never raises, whatever one value of the file is replaced by", function()
		World.run(function(fixture)
			local context = Profile.context()
			local pairs_config = { ab = { tap = "escape", hold = "shift", combo = "output" } }
			for _, document in ipairs({
				Profile.profile(Profile.block(Profile.V107, context, TAPS, pairs_config), Profile.timings()),
				Profile.profile(Profile.paused_block()),
			}) do
				document.profiles[1].virtual_hid_keyboard = { country_code = 0 }
				local raised = {}
				each_damage(document, "document", function(where)
					World.install(fixture, document)
					local merge_ok, merge_err = pcall(fixture.Generator.merge_into_existing_config,
						World.incoming(), World.PATH, {}, context)
					if not merge_ok then raised[#raised + 1] = where .. " merged: " .. tostring(merge_err) end
				end)
				helpers.assert_eq(raised, {})
			end
		end)
	end)

	helpers.it("skips a pair of the catalogue that lacks its first key", function()
		World.run(function(fixture)
			local context = Profile.context()
			local block = Profile.block(Profile.V107, context, TAPS, { ab = { tap = "escape" } })
			context.mod_combos[2].from.simultaneous = { [2] = { key_code = "a" } }
			Profile.migrates(fixture, block, context, Profile.timings())
		end)
	end)
end)
