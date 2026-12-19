--- tests/unit/menu/ui/tray/test_menu_window_adapter.lua

--- ==============================================================================
--- MODULE: Tray Menu Window Adapter Tests
--- DESCRIPTION:
--- The adapter that finds the open tray menu among the window server's
--- windows: this process's pop-up menu windows, the root one hanging from the
--- status item, never a submenu, another app's menu or a window of another level.
---
--- ROOT CAUSE ENCODED: the header pill's centring measures this window; a
--- submenu or a foreign menu read as the root would centre the pill on the
--- wrong width, and an Accessibility read of this process's own menu waits out
--- the messaging timeout, so the adapter must not use hs.axuielement at all.
--- ==============================================================================

local helpers = require("tests.helpers")

-- This process, as the hs stub names it.
local PID = 7001

--- A window-server entry.
--- @param pid number Owner process.
--- @param layer number Window level.
--- @param x number Left edge.
--- @param y number Top edge.
--- @param w number Width.
--- @return table entry
local function entry(pid, layer, x, y, w)
	return { kCGWindowOwnerPID = pid, kCGWindowLayer = layer,
		kCGWindowBounds = { X = x, Y = y, Width = w, Height = 400 } }
end

--- Loads the adapter over a window list.
--- @param windows table|function The entries, or a function standing for hs.window.list.
--- @return table adapter
local function load(windows)
	return helpers.load_with_stubs("tray.adapters.menu_window", {
		window = { list = type(windows) == "function" and windows or function(all)
			assert(all == true, "every on-screen window is listed, not only standard ones")
			return windows
		end },
	})
end

-- The status item, 1200 points from the left of the primary screen.
local MENUBAR = { frame = function() return { x = 1200, y = 0, w = 30, h = 24 } end }

helpers.describe("tray menu window: the open root menu", function()
	helpers.it("reads the root menu of this process, never a submenu or another app's", function()
		local adapter = load({
			entry(PID, 0, 0, 0, 2000),           -- a window of another level
			entry(999, 101, 1180, 30, 500),      -- another app's menu
			entry(PID, 101, 1300, 120, 260),     -- a submenu, lower and beside the item
			entry(PID, 101, 1190, 30, 311.6),    -- the root menu
		})
		local frame, why = adapter.root_menu_frame(MENUBAR)
		helpers.assert_nil(why)
		helpers.assert_eq(frame.w, 311.6)
		helpers.assert_eq(frame.x, 1190)
	end)

	helpers.it("prefers the highest overlapping menu when a submenu overlaps the item", function()
		local adapter = load({ entry(PID, 101, 1000, 140, 300), entry(PID, 101, 1100, 30, 320) })
		helpers.assert_eq(adapter.root_menu_frame(MENUBAR).w, 320)
	end)

	helpers.it("answers closed tokens when no menu can be read", function()
		helpers.assert_eq(select(2, load({ entry(PID, 101, 10, 30, 300) }).root_menu_frame(MENUBAR)), "not_open")
		helpers.assert_eq(select(2, load({}).root_menu_frame(nil)), "no_status_item")
		helpers.assert_eq(select(2, load(function() error("window server") end).root_menu_frame(MENUBAR)),
			"no_window_list")
	end)

	helpers.it("reads the macOS version as major.minor.patch", function()
		helpers.assert_eq(load({}).os_version(), "14.0.0")
	end)

	helpers.it("never asks Accessibility for this process's own menu", function()
		local source = helpers.read_module_source("tray.adapters.menu_window")
		local code = source:gsub("%-%-[^\n]*", "")
		helpers.assert_true(not code:find("axuielement", 1, true), "the adapter reads the window server only")
	end)
end)
