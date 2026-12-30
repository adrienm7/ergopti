--- tests/unit/menu/linux_menu_mut/test_menu_dialogs_part2_mut.lua

--- ==============================================================================
--- MODULE: Menu Dialog Commands And Parameterized Bindings (Linux)
--- DESCRIPTION:
--- The exact dialog command lines, how each exit reads, the collection of an
--- action parameter by kind and the action picker and slot rows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.menu_dialogs_mut_fixture")
local ABSENT = Fixture.ABSENT
local with_dialogs = Fixture.with_dialogs
local with_picker = Fixture.with_picker

helpers.describe("menu dialogs: the rows under a slot", function()
	helpers.it("offers pick and clear for a bound slot and pick alone otherwise (menu-mut)", function()
		with_picker({ template_answer = { "pick", "clear" } }, function(Dialogs, world)
			local assigned = {}
			local rows = Dialogs.slot_binding_rows("Slot", "copy", "tap", function(option) assigned[#assigned + 1] = option end)
			helpers.assert_true(rawequal(rows, world.template_answer))
			local template = world.templates[1]
			helpers.assert_eq(template.menu, "slot_binding_frame")
			helpers.assert_eq(template.getters.slot_binding_has_action(), true)
			template.commands.slot_binding_clear()
			helpers.assert_eq(assigned[1], "none")
			template.commands.slot_binding_pick()
			helpers.assert_eq(world.opened[1].options.title, "Slot")
			helpers.assert_eq(world.opened[1].options.current, "copy")
			world.opened[1].confirm("paste", {}, nil)
			helpers.assert_eq(assigned[2], "paste")
			helpers.assert_eq(#world.offered, 0)
			world.template_answer = { "pick" }
			rows = Dialogs.slot_binding_rows("Slot", "none", "tap", function() end, "the-ref")
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq(world.templates[2].getters.slot_binding_has_action(), false)
			helpers.assert_eq(world.offered[1][1], "the-ref")
			world.offered[1][2]()
			helpers.assert_eq(world.opened[2].options.current, "none")
		end)
	end)

	helpers.it("withdraws the whole submenu when the declaration does not match (menu-mut)", function()
		for _, case in ipairs({ { "copy", { "one" } }, { "none", { "one", "two" } }, { "copy", "rows" },
			{ "copy", { "a", "b", "c" } } }) do
			with_picker({ template_answer = case[2] }, function(Dialogs, world)
				local rows = Dialogs.slot_binding_rows("Slot", case[1], "tap", function() end, "ref")
				helpers.assert_eq(#rows, 0)
				helpers.assert_eq(#world.offered, 0)
			end)
		end
		with_picker({}, function(Dialogs, world)
			helpers.assert_eq(#Dialogs.slot_binding_rows("S", "none", "tap", function() end, "ref"), 0)
			helpers.assert_eq(#world.offered, 0)
		end)
		for _, broken in ipairs({ false, "no table" }) do
			local preload = package.preload["menu.engine.manifest_menu"]
			package.preload["menu.engine.manifest_menu"] = function()
				if broken == false then error("none") end
				return broken
			end
			local ok, err = pcall(function()
				with_dialogs({ manifest = ABSENT }, function(Dialogs)
					helpers.assert_eq(#Dialogs.slot_binding_rows("S", "none", "tap", function() end, "ref"), 0)
				end)
			end)
			package.preload["menu.engine.manifest_menu"] = preload
			helpers.assert_true(ok, tostring(err))
		end
	end)
end)
