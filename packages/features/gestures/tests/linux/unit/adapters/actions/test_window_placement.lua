--- tests/unit/gestures/adapters/actions/test_window_placement.lua

--- ==============================================================================
--- MODULE: Window Placement on X11 (Linux)
--- DESCRIPTION:
--- Replays the shared zone vectors, then drives the placement through a recorded
--- shell with the text the real tools print.
---
--- ROOT CAUSES ENCODED:
--- 1. Only the left and right halves existed, as keystrokes few desktops share.
--- 2. EWMH sizes the window inside its title bar, and a GTK window counts its
---    shadow in its size: a placement that ignores either leaves a gap or runs
---    under the panel.
--- 3. A maximized window declares neither, so it is measured after it took its
---    own size back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Display = require("core.ui.engine.display_server")
local Shell = require("core.process.adapters.shell_runner")
local Zones = require("shortcuts.engine.actions.window_zones")

local MONITORS = "Monitors: 2\n"
	.. " 0: +*eDP-1 1920/344x1080/194+0+0  eDP-1\n"
	.. " 1: +HDMI-1 2560/597x1440/336+1920+0  HDMI-1\n"

--- What the state command prints for one window.
--- @param options table { x, y, w, h, frame, shadow, state, kind }.
--- @return string
local function state_text(options)
	return "WINDOW=" .. (options.id or "4194311") .. "\n"
		.. "_NET_WM_WINDOW_TYPE(ATOM) = " .. (options.kind or "_NET_WM_WINDOW_TYPE_NORMAL") .. "\n"
		.. "_NET_WM_STATE(ATOM) = " .. (options.state or "_NET_WM_STATE_FOCUSED") .. "\n"
		.. (options.frame and ("_NET_FRAME_EXTENTS(CARDINAL) = " .. options.frame .. "\n") or "_NET_FRAME_EXTENTS:  not found.\n")
		.. (options.shadow and ("_GTK_FRAME_EXTENTS(CARDINAL) = " .. options.shadow .. "\n") or "_GTK_FRAME_EXTENTS:  not found.\n")
		.. "\nxwininfo: Window id: 0x400007 \"notes\"\n\n"
		.. "  Absolute upper-left X:  " .. options.x .. "\n  Absolute upper-left Y:  " .. options.y .. "\n"
		.. "  Relative upper-left X:  1\n  Relative upper-left Y:  37\n"
		.. "  Width: " .. options.w .. "\n  Height: " .. options.h .. "\n  Border width: 0\n"
		.. "_NET_WORKAREA(CARDINAL) = 0, 0, 4480, 1440, 0, 30, 4480, 1410\n"
		.. "_NET_CURRENT_DESKTOP(CARDINAL) = 1\n" .. MONITORS
end

--- Runs one placement.
--- @param action string
--- @param texts table What each state read answers, in order.
--- @param session string|nil Display server kind.
--- @return table wmctrl The wmctrl arguments of each command, in order.
--- @return any started
--- @return table delays
local function run(action, texts, session)
	local calls, delays, read = {}, {}, 0
	Display._set_for_test(session or Display.X11, "")
	Shell._set_runner(function(cmd)
		if cmd:find("getactivewindow", 1, true) then
			read = read + 1
			return texts[read] or ""
		end
		calls[#calls + 1] = cmd:match("wmctrl (.+)$") or cmd
		return true
	end)
	local ok, started = pcall(function()
		return helpers.load_module("gestures.adapters.window_placement").run(action, {
			shell = Shell, screens = require("gestures.adapters.pointer_warp"), settle_ms = 150,
			after = function(seconds, callback)
				delays[#delays + 1] = seconds
				callback()
			end,
		})
	end)
	Shell._reset_runner()
	Display._set_for_test(nil, nil)
	if not ok then error(started, 0) end
	return calls, started, delays
end

helpers.describe("window zones (window-zone-vectors)", function()
	local file = assert(io.open(require("core.fs.engine.paths").shared("tests/corpus/window_zones/vectors.json"), "r"))
	local corpus = assert(require("core.text.engine.json").decode_lossless(file:read("*a")))
	file:close()

	helpers.it("every zone covers the rectangle of the shared vectors (window-zone-vectors)", function()
		for _, vector in ipairs(corpus.zones) do
			local checked = 0
			for action, zone in pairs(Zones.ZONES) do
				local rect = Zones.place(vector.area, zone)
				helpers.assert_eq({ rect.x, rect.y, rect.w, rect.h }, vector.expected[action], vector.id .. " " .. action)
				checked = checked + 1
			end
			for _ in pairs(vector.expected) do checked = checked - 1 end
			helpers.assert_eq(checked, 0, "the vectors name exactly the zones")
		end
	end)

	helpers.it("a centered window never leaves its corner out of reach (window-zone-vectors)", function()
		for _, vector in ipairs(corpus.center) do
			helpers.assert_eq({ Zones.center(vector.area, vector.size[1], vector.size[2]) }, vector.expected, vector.id)
		end
	end)
end)

helpers.describe("linux window placement on X11 (window-placement)", function()
	helpers.it("the title bar the window manager adds is taken off the size (window-placement)", function()
		local calls = run("snap_top_left", { state_text({ x = 101, y = 137, w = 800, h = 600, frame = "1, 1, 37, 1" }) })
		-- Free area of the first screen under a 30 px panel: 1920 x 1050.
		helpers.assert_eq(calls, { "-i -r 4194311 -e 0,0,30,958,487" })
	end)

	helpers.it("the shadow of a GTK window is added to the size, on its own screen (window-placement)", function()
		local calls = run("snap_bottom_right",
			{ state_text({ x = 2000, y = 200, w = 852, h = 652, frame = "0, 0, 0, 0", shadow = "26, 26, 23, 29" }) })
		helpers.assert_eq(calls, { "-i -r 4194311 -e 0,3174,712,1332,757" })
	end)

	helpers.it("center_window keeps the size (window-placement)", function()
		local calls = run("center_window", { state_text({ x = 101, y = 137, w = 800, h = 600, frame = "0, 0, 50, 0" }) })
		helpers.assert_eq(calls, { "-i -r 4194311 -e 0,560,230,-1,-1" })
	end)

	helpers.it("a maximized window is restored, then measured (window-placement)", function()
		local maximized = state_text({ x = 0, y = 30, w = 1920, h = 1050, frame = "0, 0, 0, 0",
			state = "_NET_WM_STATE_MAXIMIZED_HORZ, _NET_WM_STATE_MAXIMIZED_VERT" })
		local own = state_text({ x = 101, y = 137, w = 800, h = 600, frame = "1, 1, 37, 1" })
		local calls, _, delays = run("snap_top_left", { maximized, own })
		helpers.assert_eq(calls, { "-i -r 4194311 -b remove,maximized_vert,maximized_horz",
			"-i -r 4194311 -e 0,0,30,958,487" })
		helpers.assert_eq(delays, { 0.15 })
		calls = run("snap_top_left", { maximized, state_text({ id = "99", x = 0, y = 0, w = 10, h = 10 }) })
		helpers.assert_eq(#calls, 1, "a window that became active meanwhile is left alone")
	end)

	helpers.it("the desktop, no window and Wayland move nothing (window-placement)", function()
		local desktop = state_text({ x = 0, y = 0, w = 1920, h = 1080, kind = "_NET_WM_WINDOW_TYPE_DESKTOP" })
		for _, case in ipairs({ { { desktop } }, { { "" } }, { { desktop }, Display.WAYLAND } }) do
			local calls, started = run("snap_top", case[1], case[2])
			helpers.assert_eq(#calls, 0)
			helpers.assert_eq(started, false)
		end
	end)
end)
