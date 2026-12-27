--- tests/unit/keyboard/engine/generator_legacy/test_generator_legacy_catalogue.lua

--- ==============================================================================
--- MODULE: Generator Legacy Catalogue
--- DESCRIPTION:
--- What the catalogue allows an old block to be proven with: aliases that send
--- the same thing under one label, but never two actions that differ, nor an
--- action whose very name changed the released rules.
--- ==============================================================================

local helpers = require("tests.helpers")
local Profile = require("tests.unit.keyboard.engine.generator_legacy.legacy_profile")
local World = Profile.World

--- An old block whose left Shift taps the given action.
local function block_with(context, tap, hold)
	return Profile.block(Profile.V107, context, { left_shift = { tap = tap, hold = hold or "shift" } })
end

--- A context with one more action, after or before the others.
local function context_with(action, first)
	local context = Profile.context()
	table.insert(context.available_actions, first and 1 or #context.available_actions + 1, action)
	return context
end

helpers.describe("The legacy catalogue", function()
	helpers.it("takes two actions that send the same thing under one label as one", function()
		World.run(function(fixture)
			for _, first in ipairs({ true, false }) do
				local context = context_with(Profile.action("escape_alias", "Escape", "escape"), first)
				Profile.migrates(fixture, block_with(context, "escape"), context, Profile.timings())
			end
		end)
	end)

	helpers.it("never guesses between two actions that differ under one label", function()
		World.run(function(fixture)
			local more = Profile.action("escape_more", "Escape", "escape")
			more.karabiner_modifiers = { "left_shift" }
			for _, other in ipairs({ Profile.action("escape_other", "Escape", "f17"), more }) do
				for _, first in ipairs({ true, false }) do
					local context = context_with(other, first)
					Profile.stays_ambiguous(fixture, block_with(context, "escape"), context, Profile.timings())
					Profile.migrates(fixture, block_with(context, "output"), context, Profile.timings(),
						"an ambiguous label nobody uses blocks nothing")
				end
			end
		end)
	end)

	helpers.it("never takes an alias for an action whose name changed the rules", function()
		World.run(function(fixture)
			for _, case in ipairs({
				{ Profile.action("shift_alias", "Shift", "left_shift"), "escape", "shift" },
				{ Profile.action("none_alias", "None"), "none", "shift" },
			}) do
				for _, first in ipairs({ true, false }) do
					local context = context_with(case[1], first)
					Profile.stays_ambiguous(fixture, block_with(context, case[2], case[3]), context, Profile.timings())
				end
			end
		end)
	end)

	helpers.it("needs the label of every action, key and pair the block names", function()
		World.run(function(fixture)
			local config = { ab = { tap = "output", combo = "escape" } }
			local taps = { left_shift = { tap = "escape", hold = "shift" } }
			for _, rename in ipairs({
				function(context) context.available_actions[2].label = "Majuscule" end,
				function(context) context.available_actions[3].label = "Echap" end,
				function(context) context.tap_hold_keys[1].label = "Maj gauche" end,
				function(context) context.tap_hold_keys[2].label = "Verr. maj." end,
				function(context) context.mod_combos[1].label = "Paire AB" end,
				function(context) context.mod_combos[1].menu_hidden = true end,
				function(context) context.mod_combos[1].from = { key_code = "a" } end,
				function(context) context.mod_combos[1].from = nil end,
				function(context) table.remove(context.mod_combos[1].from.simultaneous) end,
				function(context) context.mod_combos[1].from.simultaneous[1].key_code = "z" end,
			}) do
				local context = Profile.context()
				local block = Profile.block(Profile.V107, context, taps, config)
				rename(context)
				Profile.stays_ambiguous(fixture, block, context, Profile.timings())
			end
		end)
	end)

end)

helpers.describe("The legacy catalogue and the descriptions", function()
	helpers.it("needs the keys of the block, no more and no fewer", function()
		World.run(function(fixture)
			local context = Profile.context()
			local block = Profile.block(Profile.V107, context, {})
			context.tap_hold_keys[3] = { id = "tab", label = "Tab", from = { key_code = "tab" } }
			Profile.stays_ambiguous(fixture, block, context, Profile.timings())
			context.tap_hold_keys = { context.tap_hold_keys[1] }
			Profile.stays_ambiguous(fixture, block, context, Profile.timings())
		end)
	end)

	helpers.it("refuses labels that split a description in two ways", function()
		World.run(function(fixture)
			local context = context_with(Profile.action("split", "Escape (tap) / Output", "f18"))
			Profile.stays_ambiguous(fixture, block_with(context, "split"), context, Profile.timings())
			Profile.stays_ambiguous(fixture, block_with(context, "escape", "split"), context, Profile.timings())
			local leading = context_with(Profile.action("leading", " (tap) / Escape", "f18"))
			Profile.stays_ambiguous(fixture, block_with(leading, "leading"), leading, Profile.timings())
			context.mod_combos[1].label, context.mod_combos[2].label = "Pair", "Pair: Escape"
			table.insert(context.available_actions, Profile.action("double", "Escape: Output", "f19"))
			local block = Profile.block(Profile.V107, context, {}, { ab = { combo = "double" } })
			Profile.stays_ambiguous(fixture, block, context, Profile.timings(), "two pairs read the same description")
			context.mod_combos[2].menu_hidden = true
			Profile.migrates(fixture, block, context, Profile.timings(), "a hidden pair never had a rule")
		end)
	end)

	helpers.it("needs the action of a pair rule even when every key is known", function()
		World.run(function(fixture)
			for _, config in ipairs({ { combo = "output" }, { tap = "output" }, { hold = "output" } }) do
				local context = Profile.context()
				local block = Profile.block(Profile.V107, context, {}, { ab = config })
				context.available_actions[4].label = "Sortie"
				Profile.stays_ambiguous(fixture, block, context, Profile.timings())
			end
		end)
	end)

	helpers.it("is not misled by a label that imitates the rule of another pair", function()
		World.run(function(fixture)
			-- The chord of the second pair reads almost as a tap-hold of the first.
			local context = context_with(Profile.action("odd", "Escape (tap) / Shift (hold)1234", "f18"))
			context.mod_combos[1].label, context.mod_combos[2].label = "Pair", "Pair (a→b)"
			Profile.migrates(fixture, Profile.block(Profile.V107, context, {}, { ba = { combo = "odd" } }),
				context, Profile.timings())
			-- A pair with one key never had a rule, whatever its label says.
			context = context_with(Profile.action("odd", "Escape (b→a): Output", "f18"))
			context.mod_combos[1].label, context.mod_combos[2].label = "Pair", "Pair (a→nil): Escape"
			table.remove(context.mod_combos[1].from.simultaneous)
			Profile.migrates(fixture, Profile.block(Profile.V107, context, {}, { ba = { tap = "output" } }),
				context, Profile.timings())
		end)
	end)
end)
