--- tests/unit/menu/shortcuts/test_pair_menu_rows.lua

--- ==============================================================================
--- MODULE: Drawing the « Key combinations » Submenu (Linux)
--- DESCRIPTION:
--- What each row of the submenu says before any click: one submenu per first
--- key and hand, the set pairs ticked and counted, and the chord rows only on a
--- build that declares the chords.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.menu.shortcuts.key_combinations_menu_fixture")
local DELAY, SYMMETRIC, SWITCH = "mod_combos.simultaneous_threshold_ms", "mod_combos.symmetric", "category_enabled.key_combinations"

--- The labels of some rows, separators aside.
local function labels(rows)
	local out = {}
	for _, row in ipairs(rows) do if row.title ~= "-" then out[#out + 1] = row.title end end
	return out
end

--- The real manifest reader with some entries replaced.
--- @param replaced table Setting path -> entry, false for none.
local function features_with(replaced)
	local original, features = require("menu.engine.manifest_reader"), {}
	for name, value in pairs(original) do features[name] = value end
	features.find_entry_by_path = function(path)
		if replaced[path] ~= nil then return replaced[path] or nil end
		return original.find_entry_by_path(path)
	end
	return features
end

helpers.describe("the drawn « Key combinations » submenu", function()
	helpers.it("lists the first keys of each hand and names every slot of a pair", function()
		Fixture.with(nil, function(world)
			helpers.assert_eq(labels(world.rows), { "menu.shortcuts.key_combinations_enable", "common.restore_recommended",
				"common.clear_to_system", "menu.tapholds.symmetric", "Delay = 100 ms", "menu.tapholds.copy_tap_to_combo", "Caps", "Tab", "Space" })
			helpers.assert_eq(labels(Fixture.children(Fixture.row(world.rows, "Caps"))),
				{ "Caps + Tab: <copy> / key_name.shift / <paste>", "Caps + Space: Nothing" })
			helpers.assert_eq(labels(Fixture.children(Fixture.row(world.rows, "Space"))), { "Space + Caps: Nothing", "Space + Tab: Nothing" })
			helpers.assert_eq(labels(Fixture.children(Fixture.pair(world, "Caps", "Tab"))),
				{ "menu.tapholds.nothing_combo", "Tap = <copy>", "Hold = key_name.shift", "Together = <paste>" })
			helpers.assert_eq(labels(Fixture.children(Fixture.pair(world, "Tab", "Space"))),
				{ "menu.tapholds.nothing_combo", "Tap = Nothing", "Hold = No hold", "Together = Nothing" })
		end)
	end)
	helpers.it("ticks a set pair and its first key only, and lets only a set pair be cleared", function()
		for _, case in ipairs({
			{ '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "copy"\n', "<copy>" },
			{ '[shortcuts.key_combination_holds]\ncaps_lock_then_tab = "nav"\n', "tap_hold.hold.nav_layer" },
			{ '[mod_combos.config.caps_lock_then_tab]\ncombo = "paste"\n', "<paste>" },
		}) do
			Fixture.with({ text = case[1] }, function(world)
				local set, unset = Fixture.pair(world, "Caps", "Tab"), Fixture.pair(world, "Caps", "Space")
				helpers.assert_eq(set.title, "Caps + Tab: " .. case[2])
				helpers.assert_eq({ set.checked, unset.checked }, { true, nil })
				helpers.assert_eq({ Fixture.row(world.rows, "Caps").checked, Fixture.row(world.rows, "Tab").checked }, { true, nil })
				helpers.assert_true(not Fixture.children(set)[1].disabled, "a set pair can be cleared")
				helpers.assert_eq(Fixture.children(unset)[1].disabled, true, "nothing to clear")
				helpers.assert_eq(world.menu.assigned_count(world.ctx), 1)
			end)
		end
	end)
	helpers.it("ticks the switches as the file sets them", function()
		Fixture.with({ text = "[mod_combos]\nsymmetric = true\n" .. Fixture.TEXT }, function(world)
			helpers.assert_eq(Fixture.row(world.rows, "menu.tapholds.symmetric").checked, true)
			helpers.assert_eq(Fixture.row(world.rows, "menu.shortcuts.key_combinations_enable").checked, true)
			helpers.assert_eq(Fixture.pair(world, "Tab", "Caps").title, "Tab + Caps: <paste>", "one chord, whichever key is first")
			helpers.assert_eq(world.menu.assigned_count(world.ctx), 2)
		end)
		Fixture.with({ text = "[category_enabled]\nkey_combinations = false\n" .. Fixture.TEXT }, function(world)
			helpers.assert_eq(Fixture.row(world.rows, "menu.tapholds.symmetric").checked, false)
			helpers.assert_eq(Fixture.row(world.rows, "menu.shortcuts.key_combinations_enable").checked, false)
		end)
	end)
	helpers.it("counts the set pairs of both hands", function()
		local text = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "copy"\ntab_then_space = "copy"\nspace_then_tab = "copy"\n'
		Fixture.with({ text = text }, function(world)
			helpers.assert_eq(world.menu.assigned_count(world.ctx), 3)
			helpers.assert_eq(world.menu.assigned_count({}), 0)
		end)
		Fixture.with({ text = text, undeclared = true }, function(world) helpers.assert_eq(world.menu.assigned_count(world.ctx), 3) end)
	end)
	helpers.it("names a stored hold the menu does not offer as no hold", function()
		Fixture.with({ prepare = function(world)
			world.ctx.tap_holds.hold_options = function() return { { id = "", kind = "none", i18n = "tap_hold.hold.none" } } end
		end }, function(world)
			helpers.assert_eq(Fixture.children(Fixture.pair(world, "Caps", "Tab"))[4].title, "Hold = No hold")
			Fixture.click(Fixture.children(Fixture.pair(world, "Caps", "Tab"))[4])
			helpers.assert_eq(world.picker.current, "none")
		end)
	end)
end)

helpers.describe("the submenu of a build that lacks a part", function()
	--- Asserts that no row of the chords is drawn, and that the others are.
	local function assert_no_chord(world, label)
		helpers.assert_nil(Fixture.row(world.rows, "Delay = "), label)
		local pair = Fixture.children(Fixture.pair(world, "Caps", "Space"))
		helpers.assert_eq(labels(pair), { "menu.tapholds.nothing_combo", "Tap = Nothing", "Hold = No hold" }, label)
		for _, name in ipairs({ "menu.tapholds.symmetric", "menu.tapholds.copy_tap_to_combo" }) do
			local row = Fixture.row(world.rows, name)
			helpers.assert_true(row == nil or (row.fn == nil and row.checked ~= true), label .. ": " .. name)
		end
	end
	helpers.it("draws no chord row where the chords are not declared", function()
		for index, replaced in ipairs({ { [DELAY] = false }, { [SYMMETRIC] = false }, { [DELAY] = { type = "text", default = 100 } },
			{ [SYMMETRIC] = { type = "text", default = false } }, { [DELAY] = "x" }, { [SYMMETRIC] = "x" } }) do
			Fixture.with({ features = features_with(replaced) }, function(world) assert_no_chord(world, "declaration " .. index) end)
		end
	end)
	helpers.it("draws no chord row when the settings owner answers none of the chord's questions", function()
		for _, name in ipairs({ "get_chord", "chord_settings", "chord_pair" }) do
			Fixture.with({ prepare = function(world) world.state.module[name] = nil end }, function(world) assert_no_chord(world, name) end)
		end
	end)
	helpers.it("draws no delay row while the chord settings are unreadable", function()
		Fixture.with({ text = "mod_combos = []\n" }, function(world)
			helpers.assert_nil(Fixture.row(world.rows, "Delay = "))
			helpers.assert_eq(world.state.errors, {}, "the row is left out, not lost to an error")
			helpers.assert_eq(Fixture.row(world.rows, "menu.tapholds.symmetric").checked, false)
			helpers.assert_eq(Fixture.click(Fixture.row(world.rows, "menu.tapholds.symmetric")), false)
			helpers.assert_eq({ #world.errors, #world.writes }, { 1, 0 })
		end)
	end)
	helpers.it("draws nothing without the feature, the tap-hold owner or the actions", function()
		for _, entry in ipairs({ false, "x", { type = "text", default = true }, { type = "boolean", default = false } }) do
			Fixture.with({ features = features_with({ [SWITCH] = entry }) }, function(world) helpers.assert_eq(world.rows, {}) end)
		end
		Fixture.with(nil, function(world)
			local actions = world.ctx.gestures
			world.ctx.gestures = nil
			helpers.assert_eq(world.draw(), {})
			world.ctx.gestures, world.ctx.tap_holds = actions, nil
			helpers.assert_eq(world.draw(), {})
		end)
	end)
	helpers.it("grays the slots and the delay, and offers no editor, while the settings cannot be written", function()
		local Editors
		Fixture.with({ prepare = function(world)
			world.settled = function() return false end
			Editors = require("keyboard.engine.setting_editors")
		end }, function(world)
			local slots = Fixture.children(Fixture.pair(world, "Caps", "Tab"))
			helpers.assert_eq({ slots[3].disabled, slots[4].disabled, slots[5].disabled }, { true, true, true })
			helpers.assert_eq(Fixture.row(world.rows, "Delay = ").disabled, true)
			for _, slot in ipairs({ "tap", "hold", "chord" }) do
				helpers.assert_eq(Editors.has({ family = "pair", first = "caps_lock", second = "tab", slot = slot }), false, slot)
			end
			helpers.assert_eq(world.errors, {}, "drawing reports nothing")
		end)
		Fixture.with(nil, function(world)
			local slots = Fixture.children(Fixture.pair(world, "Caps", "Tab"))
			helpers.assert_eq({ slots[3].disabled, slots[4].disabled, slots[5].disabled }, {})
			helpers.assert_true(not Fixture.row(world.rows, "Delay = ").disabled)
		end)
	end)
end)
