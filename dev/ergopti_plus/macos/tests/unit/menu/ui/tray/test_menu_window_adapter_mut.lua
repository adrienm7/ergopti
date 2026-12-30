--- tests/unit/menu/ui/tray/test_menu_window_adapter_mut.lua

--- ==============================================================================
--- MODULE: Tray Menu Window Adapter Boundaries
--- DESCRIPTION:
--- The exact overlap edges, filters, refusal tokens and version format of the
--- adapter that reads the open tray menu from the window list.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.support.menu.small_modules_recorder_mut")

local MODULE = "tray.adapters.menu_window"
local PID = 4242

-- The status item spans x 100 to 130.
local ITEM = { frame = function() return { x = 100, y = 0, w = 30, h = 24 } end }

--- A window-server entry of this process's menu level unless overridden.
local function entry(x, y, w, height, pid, layer)
	return { kCGWindowOwnerPID = pid or PID, kCGWindowLayer = layer or 101,
		kCGWindowBounds = { X = x, Y = y, Width = w, Height = height or 400 } }
end

--- Runs a body over a fresh adapter; fixture fields drive the hs double.
local function with_adapter(body)
	local f = { windows = {}, listed = {}, version = { major = 15, minor = 3, patch = 1 } }
	local hs = {
		processInfo = { processID = PID },
		window = { list = function(all)
			f.listed[#f.listed + 1] = all
			return f.windows
		end },
		host = { operatingSystemVersion = function() return f.version end },
	}
	f.hs = hs
	Recorder.with_hs(hs, function()
		Recorder.with_modules({ MODULE }, {}, function() body(require(MODULE), f) end)
	end)
end





-- ===============================
-- ===============================
-- ======= 1/ Root Menu ==========
-- ===============================
-- ===============================

helpers.describe("tray menu window: overlap and choice", function()
	helpers.it("answers the whole frame of the menu overlapping by one point", function()
		for _, x in ipairs({ 129, -199 + 0 }) do
			with_adapter(function(adapter, f)
				helpers.assert_eq(adapter.POPUP_MENU_LAYER, 101)
				f.windows = { entry(x, 25, 300, 410) }
				local frame, why = adapter.root_menu_frame(ITEM)
				helpers.assert_eq(frame, { x = x, y = 25, w = 300, h = 410 })
				helpers.assert_eq(why, nil)
				helpers.assert_eq(f.listed, { true })
			end)
		end
	end)

	helpers.it("excludes a menu that only touches an edge of the item", function()
		for _, x in ipairs({ 130, -200 }) do
			with_adapter(function(adapter, f)
				f.windows = { entry(x, 25, 300) }
				local frame, why = adapter.root_menu_frame(ITEM)
				helpers.assert_eq({ frame, why }, { nil, "not_open" })
			end)
		end
	end)

	helpers.it("takes the highest menu, and the first of two at one height", function()
		with_adapter(function(adapter, f)
			f.windows = { entry(100, 60, 200), entry(100, 30, 210), entry(100, 30, 220), entry(100, 31, 230) }
			helpers.assert_eq(adapter.root_menu_frame(ITEM).w, 210)
		end)
	end)

	helpers.it("skips entries that are not this process's menus", function()
		with_adapter(function(adapter, f)
			f.windows = {
				"not a window",
				{ kCGWindowOwnerPID = PID, kCGWindowLayer = 101 },
				{ kCGWindowOwnerPID = PID, kCGWindowLayer = 101, kCGWindowBounds = 3 },
				{ kCGWindowOwnerPID = PID, kCGWindowLayer = 101, kCGWindowBounds = { X = 100, Y = 1 } },
				entry(100, 2, 300, 400, 1, 101),
				entry(100, 3, 300, 400, PID, 100),
				entry(100, 4, 300, 400, PID, 102),
				entry(100, 50, 240),
			}
			helpers.assert_eq(adapter.root_menu_frame(ITEM).w, 240)
		end)
	end)
end)

helpers.describe("tray menu window: refusals", function()
	helpers.it("needs a status item with a numeric frame", function()
		with_adapter(function(adapter, f)
			for _, menubar in ipairs({
				false,
				{},
				{ frame = function() error("gone") end },
				{ frame = function() return nil end },
				{ frame = function() return { x = "100", w = 30 } end },
				{ frame = function() return { x = 100 } end },
			}) do
				local frame, why = adapter.root_menu_frame(menubar or nil)
				helpers.assert_eq({ frame, why }, { nil, "no_status_item" })
			end
			helpers.assert_eq(f.listed, {})
		end)
	end)

	helpers.it("needs a numeric process id", function()
		for _, info in ipairs({ 5, {}, { processID = "4242" } }) do
			with_adapter(function(adapter, f)
				f.hs.processInfo = info
				local frame, why = adapter.root_menu_frame(ITEM)
				helpers.assert_eq({ frame, why }, { nil, "no_process_id" })
			end)
		end
		with_adapter(function(adapter, f)
			f.hs.processInfo = nil
			helpers.assert_eq(select(2, adapter.root_menu_frame(ITEM)), "no_process_id")
		end)
	end)

	helpers.it("needs a window list", function()
		for _, list in ipairs({ function() error("denied") end, function() return nil end,
			function() return "windows" end }) do
			with_adapter(function(adapter, f)
				f.hs.window.list = list
				local frame, why = adapter.root_menu_frame(ITEM)
				helpers.assert_eq({ frame, why }, { nil, "no_window_list" })
			end)
		end
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Version ============
-- ===============================
-- ===============================

helpers.describe("tray menu window: macOS version", function()
	helpers.it("formats every part and defaults the absent ones to zero", function()
		with_adapter(function(adapter, f)
			helpers.assert_eq(adapter.os_version(), "15.3.1")
			f.version = { major = 26 }
			helpers.assert_eq(adapter.os_version(), "26.0.0")
		end)
	end)

	helpers.it("answers nothing for an unreadable version", function()
		with_adapter(function(adapter, f)
			for _, version in ipairs({ false, "15.3", {}, { major = "15" } }) do
				f.version = version
				helpers.assert_eq(adapter.os_version(), nil)
			end
			f.hs.host.operatingSystemVersion = function() error("no host") end
			helpers.assert_eq(adapter.os_version(), nil)
		end)
	end)
end)
