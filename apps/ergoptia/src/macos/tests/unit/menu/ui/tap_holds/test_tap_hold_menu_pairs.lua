--- tests/unit/menu/ui/tap_holds/test_tap_hold_menu_pairs.lua

--- ==============================================================================
--- MODULE: The Key-Combination Rows
--- DESCRIPTION:
--- Which pair rows the group draws, under which key, with which summary and
--- tick, and which chord a pair reads under symmetry.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.tap_hold_world")

local function pair(id, first, second, extra)
	local combo = { id = id, from = { simultaneous = { { key_code = first }, second and { key_code = second } or nil } } }
	for key, value in pairs(extra or {}) do combo[key] = value end
	return combo
end

local function run(body)
	World.run(function(world)
		world.formats["menu.shortcuts.key_combinations_hold_tap"] = "Tap %s"
		world.formats["menu.shortcuts.key_combinations_hold_hold"] = "Hold %s"
		world.formats["menu.shortcuts.key_combinations_chord"] = "Chord %s"
		world.native.MOD_COMBOS = {
			pair("ls_rs", "left_shift", "right_shift"), pair("rs_ls", "right_shift", "left_shift"),
			pair("tab_ls", "tab", "left_shift"),
		}
		world.native.NON_CANONICAL_COMBOS = { rs_ls = true }
		body(world)
	end)
end

local LS_RS = "key_name.left_shift + key_name.right_shift"
local RS_LS = "key_name.right_shift + key_name.left_shift"

--- The group row of a first key.
local function group(rows, name)
	for _, row in ipairs(rows) do
		if row.title == name then return row end
	end
	return nil
end

helpers.describe("a pair row", function()
	helpers.it("reads as disabled, unchecked, with the native key as its empty hold", function()
		run(function(world)
			local rows = World.combos(world)
			local row = assert(World.find(rows, LS_RS))
			helpers.assert_eq(row.title, LS_RS .. ": dialog.action_picker.disabled")
			helpers.assert_eq(row.checked == true, false)
			helpers.assert_true(World.find(row.menu, "Tap dialog.action_picker.disabled") ~= nil)
			helpers.assert_true(World.find(row.menu, "Hold tap_hold.hold.none") ~= nil)
			helpers.assert_true(World.find(row.menu, "Chord dialog.action_picker.disabled") ~= nil)
			helpers.assert_eq(row.menu[1].disabled, true, "nothing to clear")
			helpers.assert_eq(group(rows, "key_name.left_shift").checked == true, false)
		end)
	end)

	helpers.it("summarizes every assigned slot, ticks itself and its group", function()
		run(function(world)
			world.values.combo_tap_action = { ls_rs = "cut" }
			world.values.combo_hold_action = { ls_rs = "shift" }
			world.values.combo_combo_action = { ls_rs = "copy" }
			local rows = World.combos(world)
			local row = assert(World.find(rows, LS_RS))
			helpers.assert_eq(row.title, LS_RS .. ": Cut / Shift / Copy label")
			helpers.assert_eq(row.checked, true)
			helpers.assert_eq(row.menu[1].disabled == true, false)
			helpers.assert_eq(group(rows, "key_name.left_shift").checked, true)
			helpers.assert_eq(group(rows, "key_name.tab").checked == true, false)
		end)
	end)

	for name, getter in pairs({ ["that raises"] = function() error("unreadable", 0) end,
		["that answers no text"] = function() return 4 end }) do
		helpers.it("reads a slot " .. name .. " as empty", function()
			run(function(world)
				world.native.get_combo_tap_action = getter
				world.native.get_combo_hold_action = getter
				world.native.get_combo_combo_action = getter
				helpers.assert_eq(World.find(World.combos(world), LS_RS).title, LS_RS .. ": dialog.action_picker.disabled")
			end)
		end)
	end

end)

helpers.describe("a pair's chord and editors", function()
	helpers.it("reads its own chord while the order matters", function()
		run(function(world)
			world.values.combo_combo_action = { ls_rs = "cut" }
			local rows = World.combos(world)
			helpers.assert_eq(World.find(rows, RS_LS).title, RS_LS .. ": dialog.action_picker.disabled")
		end)
	end)

	helpers.it("reads the chord of the order that owns it under symmetry", function()
		run(function(world)
			world.values.combo_symmetric = true
			world.values.combo_combo_action = { ls_rs = "cut" }
			local rows = World.combos(world)
			helpers.assert_eq(World.find(rows, RS_LS).title, RS_LS .. ": Cut")
			helpers.assert_eq(World.find(rows, LS_RS).title, LS_RS .. ": Cut")
		end)
	end)

	helpers.it("keeps its own chord under symmetry when the other order is not listed", function()
		run(function(world)
			world.native.MOD_COMBOS = { pair("rs_ls", "right_shift", "left_shift") }
			world.values.combo_symmetric = true
			world.values.combo_combo_action = { rs_ls = "copy" }
			helpers.assert_eq(World.find(World.combos(world), RS_LS).title, RS_LS .. ": Copy label")
		end)
	end)

	helpers.it("offers each slot's picker to another window under its two keys", function()
		run(function(world)
			World.combos(world)
			local editors = require("keyboard.engine.setting_editors")
			local CASES = { { "tap", "tap" }, { "hold", "hold" }, { "chord", "combo" } }
			for index, case in ipairs(CASES) do
				helpers.assert_true(editors.open({ family = "pair", first = "left_shift", second = "right_shift",
					slot = case[1] }))
				local picked = world.picked[index]
				helpers.assert_eq(picked.options.presentation_suffix, LS_RS)
				world.native["set_combo_" .. case[2] .. "_action"] = function() return false end
				helpers.assert_eq(picked.confirm("none"), false)
				helpers.assert_true(World.logged(world, "error",
					"Action picker (set_combo_" .. case[2] .. "_action) setting mutation failed: "))
			end
		end)
	end)
end)

helpers.describe("the pairs the group lists", function()
	helpers.it("groups them by the key held first and grays them with the integration off", function()
		run(function(world)
			local rows = World.combos(world)
			helpers.assert_eq(#group(rows, "key_name.left_shift").menu, 1)
			helpers.assert_eq(#group(rows, "key_name.tab").menu, 1)
			helpers.assert_eq(#group(rows, "key_name.right_shift").menu, 1)
			helpers.assert_nil(group(rows, "key_name.backspace"), "a key with no pair has no group")
			world.values.enabled = false
			world.menu._reset_picker_cache()
			local off = group(World.combos(world), "key_name.tab")
			helpers.assert_eq(off.disabled, true)
			helpers.assert_nil(off.menu)
		end)
	end)

	helpers.it("leaves out hidden, one-key and keyless combos, and logs a misplaced one", function()
		run(function(world)
			world.native.MOD_COMBOS = {
				pair("shown", "left_shift", "right_shift"),
				pair("hidden", "tab", "left_shift", { menu_hidden = true }),
				pair("single", "tab"),
				{ id = "keyless" },
				pair("stray", "no_such_key", "tab"),
				pair("stray_hidden", "no_such_key", "tab", { menu_hidden = true }),
			}
			local rows = World.combos(world)
			helpers.assert_true(group(rows, "key_name.left_shift") ~= nil)
			helpers.assert_nil(group(rows, "key_name.tab"))
			local errors = World.lines(world, "error")
			local placed = {}
			for _, text in ipairs(errors) do placed[#placed + 1] = text:match("Modifier combo '([%w_]+)' begins") end
			table.sort(placed)
			helpers.assert_eq(placed, { "keyless", "stray" })
			helpers.assert_eq(#errors, 2)
		end)
	end)

	helpers.it("opens with the integration-off hint, and nothing wrong when it cannot be drawn", function()
		run(function(world)
			world.values.enabled = false
			local manifest = require("menu.engine.manifest_menu")
			local template_rows = manifest.template_rows
			manifest.template_rows = function(name, ...)
				if name == "tap_hold_karabiner_off_rows" then return nil end
				return template_rows(name, ...)
			end
			local rows = World.combos(world)
			manifest.template_rows = template_rows
			helpers.assert_nil(group(rows, "key_name.tab"), "rows without their reason are not drawn")
			helpers.assert_eq(World.lines(world, "error"), {})
		end)
	end)
end)
