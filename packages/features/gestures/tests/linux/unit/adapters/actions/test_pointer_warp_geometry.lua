--- tests/unit/gestures/adapters/actions/test_pointer_warp_geometry.lua

--- ==============================================================================
--- MODULE: Pointer Warp Geometry and Refusals (Linux)
--- DESCRIPTION:
--- Monitor edges, odd sizes and monitor counts of `center_mouse` and
--- `teleport_mouse`, and what each says when the monitors or the pointer
--- cannot be read.
--- ==============================================================================

local helpers = require("tests.helpers")
local capture = require("tests.support.logger_capture")
local Display = require("core.ui.engine.display_server")
local Shell = require("core.process.adapters.shell_runner")

local TAG = "gestures.pointer_warp"
local XRANDR = "/usr/bin/xrandr --listactivemonitors 2>/dev/null"
local LOCATE = "/usr/bin/xdotool getmouselocation --shell 2>/dev/null"
local ONE = "Monitors: 1\n 0: +*a 1001/1x801/1+100+200  a\n"
local THREE = "Monitors: 3\n 0: +*a 100/1x100/1+0+0  a\n 1: +b 100/1x100/1+100+0  b\n 2: +c 100/1x100/1+200+0  c\n"

local function warp() return helpers.load_module("gestures.adapters.pointer_warp") end

--- Runs one handler against scripted tools.
--- @return table world { queries, moves, notices, lines }
local function run(handler, monitors, location, session)
	local world = { queries = {}, moves = {}, notices = {} }
	Display._set_for_test(session or Display.X11, "")
	Shell._set_runner(function(cmd)
		world.queries[#world.queries + 1] = cmd
		if cmd == XRANDR then return monitors end
		if cmd == LOCATE then return location end
		return true
	end)
	local ok, lines = pcall(capture, function()
		warp()[handler]({
			run_background = function(cmd) world.moves[#world.moves + 1] = cmd end,
			notify = function(key) world.notices[#world.notices + 1] = key end,
		})
	end)
	Shell._reset_runner()
	Display._set_for_test(nil, nil)
	if not ok then error(lines, 0) end
	world.lines = lines
	return world
end

local function move(x, y) return "/usr/bin/xdotool mousemove " .. x .. " " .. y end





-- =============================
-- =============================
-- ======= 1/ Geometry =========
-- =============================
-- =============================

helpers.describe("pointer warp: geometry", function()
	helpers.it("a monitor holds its left and top edge but not the far ones", function()
		local Warp, monitors = warp(), { { x = 10, y = 20, w = 100, h = 50 } }
		for _, point in ipairs({ { 10, 20 }, { 109, 69 } }) do
			helpers.assert_eq(Warp.monitor_at(monitors, point[1], point[2]), 1)
		end
		for _, point in ipairs({ { 9, 20 }, { 10, 19 }, { 110, 20 }, { 10, 70 } }) do
			helpers.assert_nil(Warp.monitor_at(monitors, point[1], point[2]), point[1] .. "," .. point[2])
		end
	end)

	helpers.it("the center of an odd size is a whole pixel", function()
		helpers.assert_eq({ warp().centre({ x = 1, y = 2, w = 101, h = 51 }) }, { 51, 27 })
		helpers.assert_eq({ warp().center_target({ { x = 0, y = 0, w = 100, h = 100 } }, 500, 0) }, { nil, nil })
	end)

	helpers.it("the next monitor follows RandR order and wraps", function()
		local Warp = warp()
		local monitors = Warp.parse_monitors(THREE)
		helpers.assert_eq({ Warp.teleport_target(monitors, 50, 50) }, { 150, 50 })
		helpers.assert_eq({ Warp.teleport_target(monitors, 150, 50) }, { 250, 50 })
		helpers.assert_eq({ Warp.teleport_target(monitors, 250, 50) }, { 50, 50 })
		helpers.assert_eq({ Warp.teleport_target(monitors, 5000, 50) }, { 50, 50 }, "off every monitor starts at the first")
		helpers.assert_eq({ Warp.teleport_target({ monitors[1] }, 50, 50) }, { "single", nil })
		helpers.assert_eq({ Warp.teleport_target({}, 50, 50) }, { nil, nil })
	end)

	helpers.it("reads nothing from an absent answer and keeps negative positions", function()
		local Warp = warp()
		helpers.assert_eq(Warp.parse_monitors(nil), {})
		helpers.assert_eq({ Warp.parse_location(nil) }, { nil, nil })
		helpers.assert_eq({ Warp.parse_location("X=-12\nY=-3\n") }, { -12, -3 })
		helpers.assert_eq(Warp.parse_monitors(" 0: +HDMI-1 800/1x600/1-800-600  HDMI-1  "),
			{ { name = "HDMI-1", x = -800, y = -600, w = 800, h = 600 } })
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Handlers =========
-- =============================
-- =============================

helpers.describe("pointer warp: what center and teleport answer", function()
	helpers.it("one monitor can be centered on, and the move is logged", function()
		local world = run("center_mouse", ONE, "X=101\nY=201\n")
		helpers.assert_eq(world.queries, { XRANDR, LOCATE })
		helpers.assert_eq(world.moves, { move(600, 600) })
		local pattern = "^info gestures%.pointer_warp Pointer %a+ at 600,600%.$"
		helpers.assert_eq(#world.lines, 1)
		helpers.assert_true(world.lines[1]:match(pattern) ~= nil, world.lines[1])
	end)

	helpers.it("one monitor cannot be teleported from, and the shared notice says so", function()
		local world = run("teleport_mouse", ONE, "X=101\nY=201\n")
		helpers.assert_eq(world.moves, {})
		helpers.assert_eq(world.notices, { "shortcuts.no_other_monitor" })
		helpers.assert_eq(world.lines, { "info " .. TAG .. " teleport_mouse: single monitor — nothing to do." })
	end)

	helpers.it("a teleport logs where the pointer went", function()
		local world = run("teleport_mouse", THREE, "X=50\nY=50\n")
		helpers.assert_eq(world.moves, { move(150, 50) })
		helpers.assert_eq(world.notices, {})
		helpers.assert_eq(world.lines, { "info " .. TAG .. " Pointer teleported to 150,50." })
	end)

	helpers.it("a pointer on no monitor is not centered", function()
		local world = run("center_mouse", ONE, "X=5\nY=6\n")
		helpers.assert_eq(world.moves, {})
		helpers.assert_eq(world.lines, { "error " .. TAG .. " center_mouse: no monitor holds the pointer at 5,6." })
	end)

	helpers.it("unreadable monitors, pointer or a Wayland session move nothing", function()
		for _, handler in ipairs({ "center_mouse", "teleport_mouse" }) do
			for _, case in ipairs({
				{ "", "X=1\nY=1\n", ": RandR listed no active monitor (is xrandr installed?)." },
				{ ONE, "", ": the pointer position could not be read (is xdotool installed?)." },
				{ ONE, "X=1\nY=1\n", ": a Wayland session lets no program move the pointer.", Display.WAYLAND },
			}) do
				local world = run(handler, case[1], case[2], case[4])
				helpers.assert_eq(world.moves, {})
				helpers.assert_eq(world.notices, {})
				helpers.assert_eq(world.lines, { "error " .. TAG .. " " .. handler .. case[3] })
			end
		end
	end)
end)
