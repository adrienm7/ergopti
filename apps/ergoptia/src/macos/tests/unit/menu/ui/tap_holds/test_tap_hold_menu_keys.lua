--- tests/unit/menu/ui/tap_holds/test_tap_hold_menu_keys.lua

--- ==============================================================================
--- MODULE: A Tap-Hold Key's Row And Submenu
--- DESCRIPTION:
--- What a key row shows for its bindings, what its delay rows say and save, and
--- that the pickers it offers to other windows are its own.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.tap_hold_world")

local function run(body)
	World.run(function(world)
		world.formats["menu.tapholds.key_tap_delay"] = "Delay %s"
		world.formats["menu.tapholds.key_tap_delay_use_global"] = "Use global %s"
		world.formats["menu.tapholds.key_tap_delay_inherited"] = "global (%s)"
		world.formats["menu.tapholds.key_tap_delay_dialog_prompt"] = "Key delay, global %d"
		world.formats["menu.tapholds.key_tap_delay_dialog_title"] = "Key title"
		body(world)
	end)
end

local function key_row(world, id) return assert(World.find(World.rows(world), "key_name." .. (id or "tab")), "key row") end

helpers.describe("a key row", function()
	helpers.it("shows a dash and no tick while nothing is set", function()
		run(function(world)
			local row = key_row(world)
			helpers.assert_eq(row.title, "key_name.tab  :  —")
			helpers.assert_eq(row.checked == true, false)
			helpers.assert_eq(row.disabled == true, false)
			helpers.assert_true(#row.menu > 0)
		end)
	end)

	local BINDINGS = {
		{ tap = "cut", hold = "shift", title = "Cut  /  Shift" },
		{ tap = "copy", title = "Copy label  /  None" },
		{ hold = "shift", title = "None  /  Shift" },
		{ tap = "gone", title = "? gone  /  None" },
	}
	for _, case in ipairs(BINDINGS) do
		helpers.it("shows « " .. case.title .. " » and ticks the key", function()
			run(function(world)
				world.values.tap_action = { tab = case.tap }
				world.values.hold_action = { tab = case.hold }
				local row = key_row(world)
				helpers.assert_eq(row.title, "key_name.tab  :  " .. case.title)
				helpers.assert_eq(row.checked, true)
				helpers.assert_eq(row.menu[1].disabled == true, false, "the key can be cleared")
			end)
		end)
	end

	helpers.it("reads a binding the facade cannot give as none", function()
		run(function(world)
			world.native.get_tap_action = function() error("unreadable", 0) end
			world.native.get_hold_action = function() error("unreadable", 0) end
			helpers.assert_eq(key_row(world).title, "key_name.tab  :  —")
		end)
	end)

	helpers.it("names an action for another window", function()
		run(function(world)
			helpers.assert_eq(world.menu.action_label(world.native, "cut"), "Cut")
			helpers.assert_eq(world.menu.action_label(world.native, "copy"), "Copy label")
			helpers.assert_eq(world.menu.action_label(world.native, "absent"), "? absent")
		end)
	end)

	helpers.it("is grayed, without a submenu, while Ergopti does not use Karabiner", function()
		run(function(world)
			world.values.enabled = false
			local row = key_row(world)
			helpers.assert_eq(row.disabled, true)
			helpers.assert_nil(row.menu)
		end)
	end)

	helpers.it("logs a key the engine binds and the catalogue does not list", function()
		run(function(world)
			world.native.TAP_HOLD_KEYS = { { id = "tab" }, { id = "no_such_key" } }
			World.rows(world)
			helpers.assert_true(World.logged(world, "error",
				"Tap-hold key 'no_such_key' is missing from [tap_hold.catalog]"))
			helpers.assert_eq(#World.lines(world, "error"), 1)
		end)
	end)
end)

helpers.describe("a key's delay rows", function()
	local function delay_rows(world)
		local rows = key_row(world).menu
		return { set = assert(World.find(rows, "Delay ")), global = assert(World.find(rows, "Use global ")) }
	end

	helpers.it("say the global delay while the key follows it", function()
		run(function(world)
			world.values.tap_hold_timeout = 250
			local rows = delay_rows(world)
			helpers.assert_eq(rows.set.title, "Delay global (250 ms)")
			helpers.assert_eq(rows.global.title, "Use global 250 ms")
			helpers.assert_eq(rows.global.checked, true)
			helpers.assert_eq(rows.global.disabled, true)
		end)
	end)

	helpers.it("say the key's own delay when it has one", function()
		run(function(world)
			world.values.tap_timeout = { tab = 1250 }
			local rows = delay_rows(world)
			helpers.assert_eq(rows.set.title, "Delay 1,2 s")
			helpers.assert_eq(rows.global.checked == true, false)
			helpers.assert_eq(rows.global.disabled == true, false)
		end)
	end)

	helpers.it("fall back to the default global delay and ignore an unreadable own one", function()
		run(function(world)
			world.native.get_tap_hold_timeout = function() return nil end
			world.native.get_tap_timeout = function() error("unreadable", 0) end
			local rows = delay_rows(world)
			helpers.assert_eq(rows.set.title, "Delay global (200 ms)")
			rows.set.fn()
			helpers.assert_true(world.dialogs[1]:find('default answer "200"', 1, true) ~= nil, world.dialogs[1])
		end)
	end)

	helpers.it("ask with the global delay in the prompt and the key's delay filled in", function()
		run(function(world)
			world.values.tap_hold_timeout = 250
			world.values.tap_timeout = { tab = 700 }
			world.answer = "400"
			helpers.assert_eq(delay_rows(world).set.fn(), true)
			local title = require("core.ui._generated.window_titles").compose("Key title")
			helpers.assert_eq(world.dialogs, { 'display dialog "Key delay, global 250" default answer "700" with title "'
				.. title .. '" buttons {"button.cancel", "button.ok"} default button "button.ok"' })
			helpers.assert_eq(world.focused, 1)
			helpers.assert_eq(world.writes, { { "set_tap_timeout", "tab", 400 } })
		end)
	end)

	helpers.it("name the refused change, whether a delay or a return to the global one", function()
		run(function(world)
			world.values.tap_timeout = { tab = 700 }
			world.receipt = false
			local rows = delay_rows(world)
			helpers.assert_eq(rows.set.fn(), false)
			helpers.assert_true(World.logged(world, "error", "Per-key tap/hold timeout setting mutation failed: "))
			world.answer = ""
			helpers.assert_eq(rows.set.fn(), false)
			helpers.assert_eq(World.lines(world, "error")[2]:find("Per-key timeout reset setting mutation failed: ", 1, true), 1)
			helpers.assert_eq(rows.global.fn(), false)
			helpers.assert_eq(World.lines(world, "error")[3]:find("Per-key timeout reset setting mutation failed: ", 1, true), 1)
		end)
	end)
end)

helpers.describe("a key's pickers", function()
	helpers.it("can be opened by another window under the key and slot they set", function()
		run(function(world)
			World.rows(world)
			local editors = require("keyboard.engine.setting_editors")
			for index, case in ipairs({ { "tap", "set_tap_action" }, { "hold", "set_hold_action" } }) do
				helpers.assert_true(editors.open({ family = "tap_hold", key = "tab", slot = case[1] }))
				local picked = world.picked[index]
				helpers.assert_eq(picked.options.presentation_suffix, "key_name.tab")
				world.receipt = false
				helpers.assert_eq(picked.confirm("none"), false)
				helpers.assert_eq(world.writes[index], { case[2], "tab", "none" })
				helpers.assert_true(World.logged(world, "error",
					"Action picker (" .. case[2] .. ") setting mutation failed: "))
			end
		end)
	end)

	helpers.it("opens a tap-dance slot's picker named for its key", function()
		run(function(world)
			world.native.get_dance_slot = function() return "none" end
			local rows = key_row(world).menu
			helpers.assert_true(rows[#rows].fn())
			helpers.assert_eq(world.picked[1].options.presentation_suffix, "key_name.tab")
		end)
	end)
end)
