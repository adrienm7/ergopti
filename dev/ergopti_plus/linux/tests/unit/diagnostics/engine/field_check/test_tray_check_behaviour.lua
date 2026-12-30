--- tests/unit/diagnostics/engine/field_check/test_tray_check_behaviour.lua

--- ==============================================================================
--- MODULE: Tray Check Behaviour (Linux)
--- DESCRIPTION:
--- The « tray » check over a scripted menu tree: its pure readings and how the
--- item and its menu are found.
--- ==============================================================================

local helpers = require("tests.helpers")
local Panel = require("tests.support.diagnostics.tray_check_panel")
local Check = require("diagnostics.engine.field_check.tray_check")
local Report = require("diagnostics.engine.field_check.report")

local make_world = Panel.make_world
local run = Panel.run
local steps_of = Panel.steps_of
local count = Panel.count
local NAME, PATH = Panel.NAME, Panel.PATH

helpers.describe("tray check pure readings behaviour", function()
	helpers.it("names its interfaces and bounds", function()
		helpers.assert_eq(Check.MENU_INTERFACE, "com.canonical.dbusmenu")
		helpers.assert_eq(Check.ITEM_INTERFACE, "org.kde.StatusNotifierItem")
		helpers.assert_eq(Check.WATCHER_NAME, "org.kde.StatusNotifierWatcher")
		helpers.assert_eq(Check.WATCHER_PATH, "/StatusNotifierWatcher")
		helpers.assert_eq(Check.DEFAULT_ITEM_PATH, "/StatusNotifierItem")
		helpers.assert_eq(Check.SETTLE_ATTEMPTS, 12)
		helpers.assert_eq(Check.SETTLE_INTERVAL_MS, 250)
		helpers.assert_eq(Check.HOVER_EVENTS, { "hovered", "opened" })
	end)

	helpers.it("reads mnemonics out of a label", function()
		helpers.assert_eq(Check.plain_label("_a__b_c"), "a_bc")
		helpers.assert_eq(Check.plain_label(nil), "")
		helpers.assert_eq(Check.plain_label(3), "")
	end)

	helpers.it("decodes a node with the dbusmenu defaults", function()
		local node = Check.decode_node({ 1 })
		helpers.assert_eq(node, { id = 1, label = "", kind = "standard", enabled = true, visible = true, toggle_type = "",
			toggle_state = 0, submenu = false, children = {} })
		node = Check.decode_node({ type = "x", data = { 2, { type = "separator", ["toggle-type"] = 4, enabled = false,
			["toggle-state"] = "1", ["children-display"] = "submenu" }, { "junk", { 3 } } } })
		helpers.assert_eq({ node.kind, node.toggle_type, node.enabled, node.toggle_state, node.submenu },
			{ "separator", "", false, 1, true })
		helpers.assert_eq(#node.children, 1)
		helpers.assert_eq(node.children[1].id, 3)
		helpers.assert_nil(Check.decode_node("x"))
		helpers.assert_nil(Check.decode_node({ "1" }))
	end)

	helpers.it("finds a row by its start first, else by any occurrence, never a separator", function()
		local node = { children = {
			{ visible = true, kind = "separator", label = "ab" },
			{ visible = false, kind = "standard", label = "ab" },
			{ visible = true, kind = "standard", label = "x ab" },
			{ visible = true, kind = "standard", label = "abc" },
		} }
		local found, index = Check.find_row(node, "ab")
		helpers.assert_eq({ found.label, index }, { "abc", 3 })
		found, index = Check.find_row(node, "x a")
		helpers.assert_eq({ found.label, index }, { "x ab", 2 })
		found = Check.find_row(node, "b")
		helpers.assert_eq(found.label, "x ab")
		helpers.assert_nil(Check.find_row(node, "zz"))
		helpers.assert_nil(Check.find_row(node, ""))
		helpers.assert_eq(Check.visible_rows(nil), {})
	end)
end)

helpers.describe("tray check item location behaviour", function()
	helpers.it("passes the default menu, step by step, in order", function()
		local steps, order, world, result = run()
		helpers.assert_true(result.passed, Report.format_log_line(result))
		helpers.assert_eq(order, { "tray_exported", "tray_layout", "problem_rows", "suspend_before_reload",
			"shortcut_hints", "hover_keeps_checks", "configuration_titles", "reading_font_row", "debug_logs_rows",
			"emulation_radio", "emulation_live", "suspend_toggle" })
		helpers.assert_eq(steps.tray_layout, { "info", "9" })
		helpers.assert_eq(steps.problem_rows, { "pass", "0" })
		helpers.assert_eq(steps.shortcut_hints, { "pass", "2" })
		helpers.assert_eq(steps.configuration_titles, { "pass", "2" })
		helpers.assert_eq(steps.debug_logs_rows, { "pass", "unticked" })
		helpers.assert_eq(steps.emulation_radio, { "pass", "2" })
		helpers.assert_eq(steps.hover_keeps_checks, { "pass", "2" })
		helpers.assert_eq(world.events[1], "hovered")
		helpers.assert_eq(world.events[2], "opened")
		helpers.assert_eq(world.events[3], "closed")
		helpers.assert_eq(world.clicks, { "Ergopti", "None", "Suspend (s)", "Suspend (s)" })
		helpers.assert_eq(world.restored_from, "snap")
		helpers.assert_eq({ world.emulated, world.paused, world.restores }, { "None", false, 1 })
	end)

	helpers.it("asks the watcher and the item with their exact properties", function()
		local _, _, world = run()
		helpers.assert_eq({ world.calls[1], world.calls[2], world.calls[3] }, {
			"get-property org.kde.StatusNotifierWatcher /StatusNotifierWatcher org.kde.StatusNotifierWatcher "
				.. "RegisteredStatusNotifierItems",
			"get-property " .. NAME .. " " .. PATH .. " org.kde.StatusNotifierItem Id",
			"get-property " .. NAME .. " " .. PATH .. " org.kde.StatusNotifierItem Menu" })
	end)

	helpers.it("uses the default path for an item registered by name, and tries each of its paths", function()
		local _, _, world = run(make_world({ items = { NAME, 7, ":1.55/no", NAME .. "x" } }))
		helpers.assert_contains(world.calls[2], NAME .. " /StatusNotifierItem ")
		helpers.assert_eq(count(world.calls, "org.kde.StatusNotifierItem Id"), 1)
		_, _, world = run(make_world({ items = { NAME .. "/a", NAME .. "/b" }, id_reply = { ["/a"] = "other", ["/b"] = "ind" } }))
		helpers.assert_contains(world.calls[3], NAME .. " /b ")
		helpers.assert_contains(world.calls[4], NAME .. " /b org.kde.StatusNotifierItem Menu")
	end)

	helpers.it("fails tray_exported with the code of where the search stopped", function()
		for _, case in ipairs({
			{ { name = false }, "no_bus_name" },
			{ { items = "junk" }, "no_watcher" },
			{ { watcher_failure = "exit" }, "no_watcher" },
			{ { watcher_failure = "timeout" }, "timeout" },
			{ { items = { ":1.9/x" } }, "not_registered" },
			{ { id_reply = "other" }, "not_registered" },
			{ { menu_reply = "relative" }, "no_menu" },
			{ { menu_reply = 4 }, "no_menu" },
		}) do
			local steps, order = run(make_world(case[1]))
			helpers.assert_eq(steps.tray_exported, { "fail", case[2] })
			helpers.assert_eq(order, { "tray_exported" })
		end
	end)

	helpers.it("names a refused menu request by its bus failure, else error", function()
		local function refusing(method, why)
			return { intercept = function(args)
				if args[5] == method then return true, nil, why end
			end }
		end
		helpers.assert_eq(steps_of(refusing("GetLayout", "busy")).tray_layout, { "fail", "busy" })
		helpers.assert_eq(steps_of(refusing("GetLayout", nil)).tray_layout, { "fail", "error" })
		local steps = steps_of({ intercept = function(args, done)
			if args[5] == "GetLayout" then done({ data = "junk" }); return true, true end
		end })
		helpers.assert_eq(steps.tray_layout, { "fail", "bad_reply" })
	end)
end)
