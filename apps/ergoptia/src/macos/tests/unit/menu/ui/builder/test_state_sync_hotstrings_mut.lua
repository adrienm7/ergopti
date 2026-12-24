--- tests/unit/menu/ui/builder/test_state_sync_hotstrings_mut.lua

--- ==============================================================================
--- MODULE: Menu State Sync, Hotstrings
--- DESCRIPTION:
--- States what the menu state sync sends to the typing engine: preferences,
--- built-in and custom terminators, delays, text options and group switches.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fixture = require("tests.support.menu.state_sync_transcript_mut")

local World = require("tests.support.menu.state_sync_world_mut")

local Shared = require("tests.support.menu.state_sync_hotstrings_world_mut")
local CUSTOM = Shared.CUSTOM

--- A terminator list with built-in, custom and malformed entries.
local function mixed_defs()
	return { { key = "space" }, { key = "mine", custom = true }, { key = 5 }, 7, { key = "tab", custom = false } }
end

-- =================================
-- =================================
-- ======= 1/ Sync Contract ========
-- =================================
-- =================================

helpers.describe("menu state sync: contract", function()
	helpers.it("commits an empty state and reports nothing", function()
		Fixture.with_state(function(f)
			local committed, report = f.sync()
			helpers.assert_eq(committed, true)
			helpers.assert_eq(report, { failures = {}, demotions = {}, unsettled = {}, repairs = {} })
			helpers.assert_eq(f.take(), { "cipher.set_enabled false true" })
		end)
	end)

	helpers.it("refuses to seed an absent configuration and blames its caller", function()
		Fixture.with_state(function(f)
			local line
			local function seed()
				line = debug.getinfo(1, "l").currentline + 1
				f.module.sync_state_to_modules(f.state, f.saved, true, f.deps)
				return nil
			end
			local ok, message = pcall(seed)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(message:match("test_state_sync_hotstrings_mut%.lua:(.*)$"), line
				.. ": sync_state_to_modules never persists; seed config.toml after the save transaction exists")
			helpers.assert_eq(f.take(), {})
		end)
	end)
end)

-- ===============================================
-- ===============================================
-- ======= 2/ Preferences And Terminators ========
-- ===============================================
-- ===============================================

helpers.describe("menu state sync: hotstring preferences", function()
	helpers.it("hands the saved table to the owner", function()
		Fixture.with_state(function(f)
			local received
			World.keymap(f, { "apply_hotstring_preferences" })
			f.answers["keymap.apply_hotstring_preferences"] = function(saved) received = saved; return true end
			helpers.assert_eq(f.sync(), true)
			helpers.assert_true(rawequal(received, f.saved))
			helpers.assert_eq(f.lines(), { "keymap.apply_hotstring_preferences {}" })
		end)
	end)

	helpers.it("reports an owner that does not answer exactly true", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "apply_hotstring_preferences" })
			f.answers["keymap.apply_hotstring_preferences"] = 1
			local committed, report = f.sync()
			helpers.assert_eq(committed, false)
			helpers.assert_eq(report.failures, { World.failure("hotstrings", "keymap.apply_hotstring_preferences", "1") })
			helpers.assert_eq(f.lines(), { "keymap.apply_hotstring_preferences {}",
				World.refused("hotstrings", "keymap.apply_hotstring_preferences", "1") })
		end)
	end)

	helpers.it("reports saved sections no owner can take", function()
		for _, with_keymap in ipairs({ true, false }) do
			Fixture.with_state(function(f)
				if with_keymap then World.keymap(f, {}) end
				f.saved.section_states = {}
				local committed, report = f.sync()
				helpers.assert_eq(committed, false)
				helpers.assert_eq(report.failures,
					{ World.failure("hotstrings", "keymap.apply_hotstring_preferences", "owner unavailable") })
			end)
		end
	end)
end)

helpers.describe("menu state sync: built-in terminators", function()
	helpers.it("replays the built-in switches alone", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_terminator_enabled", "get_terminator_defs" })
			f.answers["keymap.get_terminator_defs"] = mixed_defs()
			f.saved.terminator_states = { space = false, tab = true, mine = true, ghost = true, [5] = true }
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(World.sorted(f.lines()), { "keymap.get_terminator_defs",
				"keymap.set_terminator_enabled space false", "keymap.set_terminator_enabled tab true" })
		end)
	end)

	helpers.it("records a switch that raises", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_terminator_enabled", "get_terminator_defs" })
			f.answers["keymap.get_terminator_defs"] = mixed_defs()
			f.answers["keymap.set_terminator_enabled"] = { raises = "boom" }
			f.saved.terminator_states = { space = false }
			local _, report = f.sync()
			helpers.assert_eq(report.failures, { World.failure("hotstrings", "keymap.set_terminator_enabled", "boom") })
		end)
	end)

	helpers.it("takes a definition list that is no list for none", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_terminator_enabled", "get_terminator_defs" })
			f.answers["keymap.get_terminator_defs"] = 5
			f.saved.terminator_states = { space = false }
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "keymap.get_terminator_defs" })
		end)
	end)

	helpers.it("asks no definitions without saved switches and both owner methods", function()
		for _, case in ipairs({
			{ saved = "text", methods = { "set_terminator_enabled", "get_terminator_defs" } },
			{ saved = { space = true }, methods = { "get_terminator_defs" } },
			{ saved = { space = true }, methods = { "set_terminator_enabled" } },
			{ saved = { space = true } },
		}) do
			Fixture.with_state(function(f)
				if case.methods then World.keymap(f, case.methods) end
				f.saved.terminator_states = case.saved
				helpers.assert_eq(f.sync(), true)
				helpers.assert_eq(f.lines(), {})
			end)
		end
	end)

	helpers.it("sends the consumed choice of the built-in terminators in one call", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "set_terminators_consume", "get_terminator_defs" })
			f.answers["keymap.get_terminator_defs"] = mixed_defs()
			f.saved.terminator_consume = { space = false, tab = true, mine = true, ghost = true, [5] = true }
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "keymap.get_terminator_defs",
				"keymap.set_terminators_consume {space=false tab=true}" })
			f.answers["keymap.set_terminators_consume"] = { raises = "boom" }
			local _, report = f.sync()
			helpers.assert_eq(report.failures, { World.failure("hotstrings", "keymap.set_terminators_consume", "boom") })
		end)
	end)

	helpers.it("sends no consumed choice without a saved table and both owner methods", function()
		for _, case in ipairs({
			{ saved = "text", methods = { "set_terminators_consume", "get_terminator_defs" } },
			{ saved = { space = true }, methods = { "get_terminator_defs" } },
			{ saved = { space = true }, methods = { "set_terminators_consume" } },
			{ saved = { space = true } },
		}) do
			Fixture.with_state(function(f)
				if case.methods then World.keymap(f, case.methods) end
				f.answers["keymap.get_terminator_defs"] = mixed_defs()
				f.saved.terminator_consume = case.saved
				helpers.assert_eq(f.sync(), true)
				helpers.assert_eq(f.lines(), {})
			end)
		end
	end)
end)

helpers.describe("menu state sync: custom terminators", function()
	helpers.it("removes the live ones from the last, then adds the saved ones", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "get_terminator_defs", "remove_custom_terminator", "add_custom_terminator",
				"validate_custom_terminator", "set_terminator_enabled" })
			f.answers["keymap.get_terminator_defs"] = { { key = "a", custom = true }, 7, { key = "space" },
				{ key = "odd", custom = 1 }, { key = "b", custom = true } }
			f.state.custom_terminators = { { key = "x", char = "X" }, { key = "y", char = "Y", label = "Why", consume = true } }
			f.saved.terminator_states = { y = false }
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), {
				"keymap.get_terminator_defs", "keymap.get_terminator_defs",
				"keymap.remove_custom_terminator b", "keymap.remove_custom_terminator a",
				"keymap.validate_custom_terminator x X X false", "keymap.add_custom_terminator x X X false",
				"keymap.validate_custom_terminator y Y Why true", "keymap.add_custom_terminator y Y Why true",
				"keymap.set_terminator_enabled y false",
			})
		end)
	end)

	helpers.it("keeps the saved list and adds nothing when a removal is refused", function()
		Fixture.with_state(function(f)
			World.keymap(f, { "get_terminator_defs", "remove_custom_terminator", "add_custom_terminator",
				"validate_custom_terminator" })
			f.answers["keymap.get_terminator_defs"] = { { key = "a", custom = true }, { key = "b", custom = true } }
			f.answers["keymap.remove_custom_terminator"] = function(key) return key ~= "b" end
			local list = { { key = "x", char = "X" }, 5 }
			f.state.custom_terminators = list
			local committed, report = f.sync()
			helpers.assert_eq(committed, false)
			helpers.assert_eq(report.failures, { World.failure("hotstrings", "keymap.remove_custom_terminator", "false") })
			helpers.assert_eq(report.repairs, {})
			helpers.assert_true(rawequal(f.state.custom_terminators, list))
			helpers.assert_eq(f.lines(), { "keymap.get_terminator_defs", "keymap.remove_custom_terminator b",
				World.refused("hotstrings", "keymap.remove_custom_terminator", "false"), "keymap.remove_custom_terminator a" })
		end)
	end)

	helpers.it("reads the live ones only when the owner can remove them", function()
		for _, method in ipairs({ "get_terminator_defs", "remove_custom_terminator" }) do
			Fixture.with_state(function(f)
				World.keymap(f, { "add_custom_terminator", method })
				helpers.assert_eq(f.sync(), true)
				helpers.assert_eq(f.lines(), {})
				helpers.assert_eq(f.state.custom_terminators, {})
			end)
		end
		Fixture.with_state(function(f)
			World.keymap(f, { "add_custom_terminator", "get_terminator_defs", "remove_custom_terminator" })
			f.answers["keymap.get_terminator_defs"] = 5
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.lines(), { "keymap.get_terminator_defs" })
		end)
	end)

	helpers.it("leaves the saved list alone without an owner that adds", function()
		for _, with_keymap in ipairs({ true, false }) do
			Fixture.with_state(function(f)
				if with_keymap then World.keymap(f, {}) end
				f.state.custom_terminators = "untouched"
				helpers.assert_eq(f.sync(), true)
				helpers.assert_eq(f.state.custom_terminators, "untouched")
			end)
		end
	end)

	helpers.it("takes a saved list that is no list for none", function()
		Fixture.with_state(function(f)
			World.keymap(f, CUSTOM)
			f.state.custom_terminators = 5
			helpers.assert_eq(f.sync(), true)
			helpers.assert_eq(f.state.custom_terminators, {})
		end)
	end)
end)
