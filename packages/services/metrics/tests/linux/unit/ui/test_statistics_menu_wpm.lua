--- tests/unit/metrics/ui/test_statistics_menu_wpm.lua

--- ==============================================================================
--- MODULE: Statistics Submenu Speed Rows (Linux)
--- DESCRIPTION:
--- The floating widget and panel readout rows: what each shows, asks and
--- rebuilds, and what happens when its module cannot load.
--- ==============================================================================

local H = require("tests.helpers")
local World = require("tests.support.metrics.module_world")
local Menu = require("tests.support.metrics.menu_world")

local WIDGET_ROW = "Widget flottant"
local READOUT_ROW = "dans la barre des menus"
local ROWS = { "graphe temps réel", "Modifier la position", "Réinitialiser" }

local function all_rows(menu, text)
	local found = {}
	local function search(rows)
		for _, row in ipairs(rows or {}) do
			if row.title and row.title:find(text, 1, true) then found[#found + 1] = row end
			search(row.submenu or row.menu)
		end
	end
	search(menu.build().submenu)
	return found
end

H.describe("statistics submenu floating widget", function()
	H.it("shows the widget's state (menu-widget-state)", function()
		Menu.with({ widget = { running = true, colors = false, graph = true, editing = true } }, function(menu)
			H.assert_eq(menu.row(WIDGET_ROW).checked, true)
			H.assert_eq(all_rows(menu, "Couleur par source")[2].checked, false)
			H.assert_eq(menu.row(ROWS[1]).checked, true)
			H.assert_eq(menu.row(ROWS[2]).checked, true)
			H.assert_true(not menu.row(ROWS[1]).disabled)
		end)
		Menu.with({ widget = { running = false, colors = true, editing = false } }, function(menu)
			H.assert_eq(menu.row(WIDGET_ROW).checked, false)
			H.assert_eq(menu.row(ROWS[2]).checked, false)
			H.assert_eq(menu.row(ROWS[1]).disabled, true)
		end)
	end)

	H.it("starts or stops the widget and rebuilds only when it changed (menu-widget-toggle)", function()
		for _, running in ipairs({ false, true }) do
			local call = running and "widget.stop" or "widget.start"
			for _, answer in ipairs({ true, false }) do
				Menu.with({ widget = { running = running }, answers = { [call] = answer } }, function(menu)
					H.assert_eq(menu.row(WIDGET_ROW).fn(), answer)
					H.assert_eq(menu.calls, { { call } })
					H.assert_eq(menu.changes(), answer and 1 or 0)
				end)
			end
		end
	end)

	H.it("color, graph and placement ask for the opposite (menu-widget-options)", function()
		for _, on in ipairs({ true, false }) do
			Menu.with({ widget = { running = true, colors = on, graph = on, editing = on } }, function(menu)
				H.assert_eq(all_rows(menu, "Couleur par source")[2].fn(), true)
				H.assert_eq(menu.row(ROWS[1]).fn(), true)
				H.assert_eq(menu.row(ROWS[2]).fn(), true)
				menu.row(ROWS[3]).fn()
				H.assert_eq(menu.calls, { { "widget.colors", not on }, { "widget.graph", not on },
					{ "widget.editing", not on }, { "widget.reset" } })
				H.assert_eq(menu.changes(), 3)
			end)
		end
	end)

	H.it("a refused option leaves the menu as it is (menu-widget-refused)", function()
		Menu.with({ widget = { running = true }, answers = { ["widget.colors"] = false, ["widget.graph"] = false,
			["widget.editing"] = false } }, function(menu)
			H.assert_eq(all_rows(menu, "Couleur par source")[2].fn(), false)
			H.assert_eq(menu.row(ROWS[1]).fn(), false)
			H.assert_eq(menu.row(ROWS[2]).fn(), false)
			H.assert_eq(menu.changes(), 0)
		end)
		Menu.with({ widget = { running = true }, context = { on_menu_changed = false } }, function(menu)
			H.assert_eq(menu.row(WIDGET_ROW).fn(), true)
			H.assert_eq(all_rows(menu, "Couleur par source")[2].fn(), true)
			H.assert_eq(menu.row(ROWS[1]).fn(), true)
			H.assert_eq(menu.row(ROWS[2]).fn(), true)
		end)
	end)
end)

H.describe("statistics submenu floating widget, continued", function()
	H.it("a widget that cannot load reads as off and its rows say why (menu-widget-absent)", function()
		Menu.with({ absent = { "metrics.ui.wpm.widget" } }, function(menu)
			local row = menu.row(WIDGET_ROW)
			H.assert_eq(row.checked, false)
			H.assert_eq(menu.row(ROWS[2]).checked, false)
			H.assert_eq(row.fn(), false)
			H.assert_contains(World.said(menu.lines, "error"), "cannot toggle anything")
			local colors = all_rows(menu, "Couleur par source")[2]
			H.assert_eq(colors.checked, false)
			H.assert_eq(menu.row(ROWS[1]).checked, false)
			H.assert_eq(colors.fn and colors.fn(), false)
			H.assert_contains(World.said(menu.lines, "error"), "colors cannot change")
			H.assert_eq(menu.row(ROWS[1]).fn(), false)
			H.assert_contains(World.said(menu.lines, "error"), "graph cannot change")
			H.assert_eq(menu.row(ROWS[2]).fn(), false)
			H.assert_contains(World.said(menu.lines, "error"), "cannot be placed by hand")
			menu.row(ROWS[3]).fn()
			H.assert_contains(World.said(menu.lines, "error"), "place cannot be reset")
		end)
	end)
end)

H.describe("statistics submenu panel readout", function()
	H.it("shows the readout's state and toggles it (menu-readout)", function()
		for _, running in ipairs({ true, false }) do
			local call = running and "readout.stop" or "readout.start"
			Menu.with({ readout = { running = running, colors = running } }, function(menu)
				H.assert_eq(menu.row(READOUT_ROW).checked, running)
				local colors = all_rows(menu, "Couleur par source")[1]
				H.assert_eq(colors.checked, running)
				H.assert_eq(colors.disabled == true, not running)
				menu.row(READOUT_ROW).fn()
				colors.fn()
				H.assert_eq(menu.calls, { { call }, { "readout.colors", not running } })
				H.assert_eq(menu.changes(), 2)
			end)
		end
	end)

	H.it("a refused change leaves the menu as it is (menu-readout-refused)", function()
		Menu.with({ readout = { running = false }, answers = { ["readout.start"] = false,
			["readout.colors"] = false } }, function(menu)
			menu.row(READOUT_ROW).fn()
			local colors = all_rows(menu, "Couleur par source")[1]
			if colors.fn then colors.fn() end
			H.assert_eq(menu.changes(), 0)
		end)
		Menu.with({ context = { on_menu_changed = false } }, function(menu)
			menu.row(READOUT_ROW).fn()
			all_rows(menu, "Couleur par source")[1].fn()
			H.assert_eq(#menu.calls, 2)
		end)
	end)

	H.it("a readout that cannot load reads as off and says why (menu-readout-absent)", function()
		Menu.with({ absent = { "metrics.ui.wpm.tray_readout" } }, function(menu)
			local row = menu.row(READOUT_ROW)
			H.assert_eq(row.checked, false)
			local colors = all_rows(menu, "Couleur par source")[1]
			H.assert_eq(colors.checked, false)
			row.fn()
			colors.fn()
			H.assert_contains(World.said(menu.lines, "error"), "No WPM tray readout module")
			H.assert_eq(menu.changes(), 0)
		end)
	end)
end)

H.describe("statistics submenu ticks", function()
	H.it("ticks the color row of a colored widget and the category while collecting (menu-ticks)", function()
		for _, on in ipairs({ true, false }) do
			Menu.with({ enabled = on, widget = { running = true, colors = on } }, function(menu)
				H.assert_eq(menu.build().checked, on, "the Metrics entry itself")
				if on then H.assert_eq(all_rows(menu, "Couleur par source")[2].checked, true) end
			end)
		end
	end)
end)
