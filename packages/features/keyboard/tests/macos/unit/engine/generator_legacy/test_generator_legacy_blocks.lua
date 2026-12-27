--- tests/unit/keyboard/engine/generator_legacy/test_generator_legacy_blocks.lua

--- ==============================================================================
--- MODULE: Generator Legacy Blocks
--- DESCRIPTION:
--- Which complete old blocks are proven ours and replaced as a whole, wherever
--- they stand among the user's rules, and which are left and reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local Profile = require("tests.unit.keyboard.engine.generator_legacy.legacy_profile")
local World = Profile.World
local personal_rule = World.support.personal_rule
local deep_copy = World.support.deep_copy

local TAPS = { left_shift = { tap = "escape", hold = "shift" }, caps_lock = { tap = "output", hold = "none" } }
local PAIRS = {
	ab = { tap = "escape", hold = "shift", combo = "output" },
	ba = { tap = "none", hold = "escape", combo = "none" },
}

helpers.describe("Legacy blocks: proven ours", function()
	helpers.it("replaces the block of every release, with its pairs and its tap-holds", function()
		World.run(function(fixture)
			for _, release in ipairs({ Profile.V1, Profile.V65, Profile.V69, Profile.V107 }) do
				for _, symmetric in ipairs({ false, true }) do
					local context = Profile.context()
					Profile.migrates(fixture, Profile.block(release, context, TAPS, PAIRS, symmetric), context,
						Profile.timings(), release .. (symmetric and " symmetric" or ""))
				end
			end
		end)
	end)

	helpers.it("replaces a block whose pairs hold one kind of rule each", function()
		World.run(function(fixture)
			for _, config in ipairs({
				{}, { ab = { combo = "output" } }, { ba = { combo = "escape" } }, { ab = { tap = "output" } },
				{ ab = { hold = "output" }, ba = { hold = "shift" } },
				{ ab = { tap = "escape", combo = "output" }, ba = { hold = "shift", combo = "escape" } },
			}) do
				local context = Profile.context()
				Profile.migrates(fixture, Profile.block(Profile.V107, context, TAPS, config), context, Profile.timings())
			end
		end)
	end)

	helpers.it("replaces a block with a delay of its own on a key", function()
		World.run(function(fixture)
			local context = Profile.context()
			local taps = { left_shift = { tap = "escape", hold = "shift", timeout_ms = 1 },
				caps_lock = { tap = "output", hold = "none", timeout_ms = 350 } }
			Profile.migrates(fixture, Profile.block(Profile.V69, context, taps), context, Profile.timings())
		end)
	end)

	helpers.it("replaces a block that is the whole list", function()
		World.run(function(fixture)
			local context = Profile.context()
			for _, case in ipairs({
				{ Profile.block(Profile.V107, context), Profile.timings() }, { Profile.paused_block() },
			}) do
				local merged, reason = Profile.merge(fixture, Profile.profile(case[1], case[2]), context)
				helpers.assert_nil(reason)
				helpers.assert_eq(Profile.names(merged), { "managed" })
			end
		end)
	end)

	helpers.it("replaces a paused block, in a profile without timings only", function()
		World.run(function(fixture)
			local context = Profile.context()
			Profile.migrates(fixture, Profile.paused_block(), context)
			Profile.stays_ambiguous(fixture, Profile.paused_block(), context, Profile.timings())
			Profile.stays_ambiguous(fixture, Profile.paused_block(), context, { mine = 1 })
			Profile.stays_ambiguous(fixture, Profile.block(Profile.V107, context), context)
		end)
	end)

	helpers.it("cleans the block of an inactive profile", function()
		World.run(function(fixture)
			local context = Profile.context()
			local document = World.personal()
			document.profiles[2] = { name = "Work", complex_modifications = { parameters = Profile.timings(),
				rules = Profile.rules(personal_rule("w"), Profile.block(Profile.V107, context, TAPS, PAIRS)) } }
			local merged, reason = Profile.merge(fixture, document, context)
			helpers.assert_nil(reason)
			helpers.assert_eq(Profile.names(merged), { "keep me", "managed" })
			helpers.assert_eq(Profile.names(merged, 2), { "w" })
			helpers.assert_eq(merged.profiles[2].complex_modifications.parameters, Profile.timings())
		end)
	end)
end)

helpers.describe("Legacy blocks: not proven", function()
	helpers.it("needs exactly the two timings the releases wrote", function()
		World.run(function(fixture)
			local context = Profile.context()
			local block = Profile.block(Profile.V107, context, TAPS, PAIRS)
			local more = Profile.timings()
			more["basic.to_delayed_action_delay_milliseconds"] = 500
			for _, parameters in ipairs({
				{}, more, { [Profile.TAP_TIMEOUT] = 200 }, { [Profile.SIMULTANEOUS] = 100 },
				{ [Profile.TAP_TIMEOUT] = 0, [Profile.SIMULTANEOUS] = 100 },
				{ [Profile.TAP_TIMEOUT] = 200, [Profile.SIMULTANEOUS] = 0.5 }, "text",
			}) do
				Profile.stays_ambiguous(fixture, block, context, parameters)
			end
		end)
	end)

	helpers.it("refuses a block with one rule missing, moved or edited", function()
		World.run(function(fixture)
			local context = Profile.context()
			local whole = Profile.block(Profile.V107, context, TAPS, PAIRS)
			-- The pair rules, second to fourth, depend on the settings: a block
			-- without one of them is the complete block of other settings.
			local function is_pair(index) return index >= 2 and index <= 4 end
			for index = 1, #whole do
				local shorter, edited = deep_copy(whole), deep_copy(whole)
				table.remove(shorter, index)
				local judge = is_pair(index) and Profile.migrates or Profile.stays_ambiguous
				judge(fixture, shorter, context, Profile.timings(), "without rule " .. index)
				edited[index].manipulators[1].type = "mine"
				Profile.stays_ambiguous(fixture, edited, context, Profile.timings(), "rule " .. index .. " edited")
				if index >= 2 and index < #whole then
					local moved = deep_copy(whole)
					moved[index], moved[index + 1] = moved[index + 1], moved[index]
					Profile.stays_ambiguous(fixture, moved, context, Profile.timings(), "rule " .. index .. " moved")
				end
			end
		end)
	end)

	helpers.it("keeps a pair rule that stands before the block", function()
		World.run(function(fixture)
			local context = Profile.context()
			local moved = Profile.block(Profile.V107, context, TAPS, PAIRS)
			moved[1], moved[2] = moved[2], moved[1]
			local merged, reason = Profile.merge(fixture, Profile.profile(moved, Profile.timings()), context)
			helpers.assert_nil(reason)
			helpers.assert_eq(Profile.names(merged), { "Pair AB: Output [chord]", "managed" })
		end)
	end)

	helpers.it("refuses a block with one rule written twice or one of the user's inside", function()
		World.run(function(fixture)
			local context = Profile.context()
			local whole = Profile.block(Profile.V107, context, TAPS, PAIRS)
			for index = 1, #whole - 1 do
				for _, inserted in ipairs({ whole[index + 1], personal_rule("mine"), { description = "bare" } }) do
					local longer = deep_copy(whole)
					table.insert(longer, index + 1, deep_copy(inserted))
					Profile.stays_ambiguous(fixture, longer, context, Profile.timings(),
						string.format("%s after rule %d", inserted.description, index))
				end
			end
		end)
	end)

end)

helpers.describe("Legacy blocks: broken or repeated", function()
	helpers.it("refuses a block holding a rule without its shape, and never breaks on it", function()
		World.run(function(fixture)
			local context = Profile.context()
			local whole = Profile.block(Profile.V107, context, TAPS, PAIRS)
			local last = #whole
			local title = whole[last].description
			--- The last key's rule with other parameters.
			local function timed(parameters)
				local rule = deep_copy(whole[last])
				rule.manipulators[#rule.manipulators].parameters = parameters
				return rule
			end
			local own_delay = { [Profile.TAP_TIMEOUT] = 0 }
			for _, broken in ipairs({
				{ last, 5 }, { last, "text" }, { last, { description = title } }, { last, { description = 5 } },
				{ last, { description = title, manipulators = {} } }, { last, timed(5) }, { last, timed({}) },
				{ last, timed({ [Profile.TAP_TIMEOUT] = "200" }) }, { last, timed(own_delay) },
				{ 2, 5 }, { 2, "text" }, { 2, { manipulators = {} } },
			}) do
				local block = deep_copy(whole)
				block[broken[1]] = broken[2]
				local merged, _, refusal = Profile.merge(fixture, Profile.profile(block, Profile.timings()), context)
				helpers.assert_nil(merged)
				helpers.assert_true(refusal.count > 0, "the rest of the block is reported")
			end
		end)
	end)

	helpers.it("refuses two blocks in one profile, and says in which", function()
		local EXPECTED = "multiple historical " .. World.PRODUCT .. " blocks match"
		World.run(function(fixture)
			local context = Profile.context()
			local normal = Profile.block(Profile.V107, context, TAPS)
			for _, case in ipairs({ { normal, Profile.timings() }, { Profile.paused_block() } }) do
				local document = World.personal()
				document.profiles[2] = { name = "Work", complex_modifications = { parameters = case[2],
					rules = Profile.rules(case[1], personal_rule("between"), deep_copy(case[1])) } }
				local merged, reason = Profile.merge(fixture, document, context)
				helpers.assert_nil(merged)
				helpers.assert_eq(reason, EXPECTED)
				helpers.assert_eq(fixture.lines("error"), { "Merge aborted in profile 2: " .. EXPECTED .. "." })
			end
		end)
	end)

	helpers.it("reports only the copy of an anchor that stands outside the proven block", function()
		World.run(function(fixture)
			local context = Profile.context()
			local _, reason, refusal = Profile.merge(fixture, Profile.profile(Profile.rules(
				deep_copy(context.static_anchors.capsword), personal_rule("mine"),
				Profile.block(Profile.V107, context, TAPS, PAIRS)), Profile.timings()), context)
			helpers.assert_contains(reason, "matches the historical CapsWord anchor")
			helpers.assert_eq(refusal.conflicts, { { profile_index = 1, rule_index = 1, description = "CapsWord" } })
		end)
	end)
end)
