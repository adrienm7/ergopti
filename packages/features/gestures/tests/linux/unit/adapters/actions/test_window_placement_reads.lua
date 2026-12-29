--- tests/unit/gestures/adapters/actions/test_window_placement_reads.lua

--- ==============================================================================
--- MODULE: Window Placement, Every Answer About the Window (Linux)
--- DESCRIPTION:
--- What a placement does when the window, its geometry, the monitors or the work
--- area answer oddly: the refusal and its logged reason, or the rectangle the
--- window manager is asked for.
--- ==============================================================================

local helpers = require("tests.helpers")
local capture = require("tests.support.logger_capture")
local Display = require("core.ui.engine.display_server")

local TAG = "gestures.window_placement"
local ONE = " 0: +*a 1000/1x800/1+0+0  a\n"
local TWO = ONE .. " 1: +b 1000/1x800/1+1000+0  b\n"

--- The text of one state read.
--- @param o table { x, y, w, h, extra, monitors } A field set to false is absent.
local function text(o)
	local function field(value, fallback, label)
		if value == false then return "" end
		return "  " .. label .. " " .. tostring(value or fallback) .. "\n"
	end
	return "WINDOW=" .. (o.id or "42") .. "\n" .. (o.extra or "")
		.. field(o.x, 100, "Absolute upper-left X:") .. field(o.y, 100, "Absolute upper-left Y:")
		.. field(o.w, 400, "Width:") .. field(o.h, 300, "Height:")
		.. (o.monitors or ONE)
end

--- Runs one placement against scripted reads.
--- @param action string
--- @param reads table What each state read answers, in order.
--- @param options table|nil { refuse = needle of the wmctrl command to fail }
--- @return table world { started, moves, reads, delays, lines }
local function run(action, reads, options)
	options = options or {}
	local world = { moves = {}, reads = {}, delays = {} }
	local shell = {
		exec = function(cmd)
			world.reads[#world.reads + 1] = cmd
			return reads[#world.reads]
		end,
		run = function(cmd)
			world.moves[#world.moves + 1] = cmd:match("wmctrl (.+)$")
			return not (options.refuse and cmd:find(options.refuse, 1, true))
		end,
	}
	Display._set_for_test(options.session or Display.X11, "")
	local ok, lines = pcall(capture, function()
		world.started = helpers.load_module("gestures.adapters.window_placement").run(action, {
			shell = shell, screens = require("gestures.adapters.pointer_warp"), settle_ms = 250,
			after = function(seconds, callback)
				world.delays[#world.delays + 1] = seconds
				callback()
			end,
		})
	end)
	Display._set_for_test(nil, nil)
	if not ok then error(lines, 0) end
	world.lines = lines
	return world
end

local function move(x, y, w, h) return string.format("-i -r 42 -e 0,%d,%d,%d,%d", x, y, w, h) end





-- ==================================
-- ==================================
-- ======= 1/ Refused reads =========
-- ==================================
-- ==================================

helpers.describe("window placement: what cannot be read", function()
	local function refused(read, reason)
		local world = run("snap_top", { read })
		helpers.assert_eq(world.started, false, reason)
		helpers.assert_eq(world.moves, {})
		helpers.assert_eq(world.lines,
			{ "warn " .. TAG .. " snap_top was refused: the active window could not be read (" .. reason .. ")." })
	end

	helpers.it("asks every fact about the window in one command", function()
		local world = run("snap_top", { text({}) })
		helpers.assert_eq(world.reads, {
			'win=$(/usr/bin/xdotool getactivewindow 2>/dev/null) && echo "WINDOW=$win"'
				.. ' && /usr/bin/xprop -id "$win" _NET_WM_WINDOW_TYPE _NET_WM_STATE _NET_FRAME_EXTENTS _GTK_FRAME_EXTENTS 2>/dev/null'
				.. ' && /usr/bin/xwininfo -id "$win" 2>/dev/null'
				.. ' && /usr/bin/xprop -root _NET_WORKAREA _NET_CURRENT_DESKTOP 2>/dev/null'
				.. ' && /usr/bin/xrandr --listactivemonitors 2>/dev/null',
		})
	end)

	helpers.it("no answer, no window, the desktop and a panel each have their reason", function()
		refused(nil, "no_answer")
		refused("", "no_window")
		refused(text({ extra = "_NET_WM_WINDOW_TYPE(ATOM) = _NET_WM_WINDOW_TYPE_DESKTOP\n" }), "desktop_shell")
		refused(text({ extra = "_NET_WM_WINDOW_TYPE(ATOM) = _NET_WM_WINDOW_TYPE_DOCK\n" }), "desktop_shell")
	end)

	helpers.it("a missing coordinate or size is no geometry", function()
		for _, key in ipairs({ "x", "y", "w", "h" }) do refused(text({ [key] = false }), "no_geometry") end
	end)

	helpers.it("no monitor is its own reason", function()
		refused(text({ monitors = "Monitors: 0\n" }), "no_monitor")
	end)

	helpers.it("a Wayland session says so and reads nothing", function()
		local world = run("snap_top", { text({}) }, { session = Display.WAYLAND })
		helpers.assert_eq(world.started, false)
		helpers.assert_eq(world.reads, {})
		helpers.assert_eq(world.lines,
			{ "error " .. TAG .. " snap_top: a Wayland session lets no program move another one's window." })
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Where it lands =========
-- ===================================
-- ===================================

helpers.describe("window placement: the rectangle asked for", function()
	local function moved(action, o, expected)
		local world = run(action, { text(o) })
		helpers.assert_eq(world.started, true)
		helpers.assert_eq(world.moves, { expected })
		helpers.assert_eq(world.lines, { "info " .. TAG .. " " .. action .. ": the active window was placed." })
	end

	helpers.it("without a work area the whole monitor is used", function()
		moved("snap_top", {}, move(0, 0, 1000, 400))
	end)

	helpers.it("reads a window left of or above the screen origin", function()
		local left = " 0: +*a 1000/1x800/1-1000-800  a\n" .. " 1: +b 1000/1x800/1+0+0  b\n"
		moved("snap_top", { x = -900, y = -700, monitors = left }, move(-1000, -800, 1000, 400))
	end)

	helpers.it("lands on the monitor holding the middle of the window", function()
		moved("snap_top", { x = 700, w = 700, monitors = TWO }, move(1000, 0, 1000, 400))
		moved("snap_top", { x = 700, w = 500, monitors = TWO }, move(0, 0, 1000, 400))
		local stacked = ONE .. " 1: +b 1000/1x800/1+0+800  b\n"
		moved("snap_top", { y = 600, h = 500, monitors = stacked }, move(0, 800, 1000, 400))
		moved("snap_top", { y = 600, h = 300, monitors = stacked }, move(0, 0, 1000, 400))
	end)

	helpers.it("the title bar and the shadow move the middle that picks the monitor", function()
		local stacked = ONE .. " 1: +b 1000/1x800/1+0+800  b\n"
		local bar, shade = "_NET_FRAME_EXTENTS(CARDINAL) = ", "_GTK_FRAME_EXTENTS(CARDINAL) = "
		moved("snap_top", { x = 750, monitors = TWO, extra = bar .. "100, 100, 0, 0\n" }, move(0, 0, 800, 400))
		moved("snap_top", { x = 850, monitors = TWO, extra = shade .. "100, 100, 0, 0\n" }, move(900, 0, 1200, 400))
		moved("snap_top", { y = 600, monitors = stacked, extra = bar .. "0, 0, 100, 100\n" }, move(0, 0, 1000, 200))
		moved("snap_top", { y = 700, monitors = stacked, extra = shade .. "0, 0, 100, 100\n" }, move(0, 700, 1000, 600))
	end)

	helpers.it("a window on no monitor goes to the first", function()
		moved("snap_top", { x = 5000, monitors = TWO }, move(0, 0, 1000, 400))
	end)

	helpers.it("a window with a partial frame list keeps zero for the rest", function()
		moved("snap_top", { extra = "_NET_FRAME_EXTENTS(CARDINAL) = 4\n" }, move(0, 0, 996, 400))
		moved("snap_top", { extra = "_GTK_FRAME_EXTENTS(CARDINAL) = 10, 20, 30, 40\n" }, move(-10, -30, 1030, 470))
		moved("snap_top", { extra = "_NET_FRAME_EXTENTS(CARDINAL) = 1, 2, 30, 4\n" }, move(0, 0, 997, 366))
	end)

	helpers.it("center_window uses the size the user sees", function()
		moved("center_window", { extra = "_NET_FRAME_EXTENTS(CARDINAL) = 10, 30, 40, 20\n" }, move(280, 220, -1, -1))
		moved("center_window", { extra = "_GTK_FRAME_EXTENTS(CARDINAL) = 10, 30, 40, 20\n" }, move(310, 240, -1, -1))
	end)

	helpers.it("the work area cuts the monitor on each side", function()
		local area = "_NET_WORKAREA(CARDINAL) = 10, 20, 900, 700\n"
		moved("snap_top", { extra = area }, move(10, 20, 900, 350))
	end)

	helpers.it("takes the work area of the current desktop", function()
		local areas = "_NET_WORKAREA(CARDINAL) = 10, 20, 900, 700, 50, 60, 800, 600\n"
		moved("snap_top", { extra = areas }, move(10, 20, 900, 350))
		moved("snap_top", { extra = areas .. "_NET_CURRENT_DESKTOP(CARDINAL) = 1\n" }, move(50, 60, 800, 300))
		moved("snap_top", { extra = areas .. "_NET_CURRENT_DESKTOP(CARDINAL) = 2\n" }, move(0, 0, 1000, 400))
	end)

	helpers.it("an incomplete work area, or one beside the monitor, is ignored", function()
		for _, area in ipairs({ "10, 20, 900", "1000, 0, 500, 800", "0, 800, 1000, 500",
			"1200, 0, 500, 800", "0, 900, 1000, 500" }) do
			moved("snap_top", { extra = "_NET_WORKAREA(CARDINAL) = " .. area .. "\n" }, move(0, 0, 1000, 400))
		end
		moved("snap_top", { extra = "_NET_WORKAREA(CARDINAL) = 999, 0, 500, 800\n" }, move(999, 0, 1, 400))
		moved("snap_top", { extra = "_NET_WORKAREA(CARDINAL) = 0, 798, 1000, 500\n" }, move(0, 798, 1000, 1))
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Refused moves ==========
-- ===================================
-- ===================================

helpers.describe("window placement: the window manager's answers", function()
	local maximized = text({ extra = "_NET_WM_STATE(ATOM) = _NET_WM_STATE_MAXIMIZED_VERT\n" })
	local RESTORE = "-i -r 42 -b remove,maximized_vert,maximized_horz"

	helpers.it("a refused move is an error and not a started placement", function()
		local world = run("snap_top", { text({}) }, { refuse = "-e 0," })
		helpers.assert_eq(world.started, false)
		helpers.assert_eq(world.lines, { "error " .. TAG .. " snap_top was refused by the window manager." })
	end)

	helpers.it("a maximized window that cannot be restored is left alone", function()
		local world = run("snap_top", { maximized }, { refuse = "-b remove" })
		helpers.assert_eq(world.started, false)
		helpers.assert_eq(world.moves, { RESTORE })
		helpers.assert_eq(world.delays, {})
		helpers.assert_eq(world.lines, { "error " .. TAG .. " snap_top: the maximized window could not be restored." })
	end)

	helpers.it("waits the settle time, then places the restored window", function()
		local world = run("snap_top", { maximized, text({}) })
		helpers.assert_eq(world.started, true)
		helpers.assert_eq(world.delays, { 0.25 })
		helpers.assert_eq(world.moves, { RESTORE, move(0, 0, 1000, 400) })
	end)

	helpers.it("drops the placement when the window is gone or another one is active", function()
		local gone = run("snap_top", { maximized, "" })
		helpers.assert_eq(gone.started, true)
		helpers.assert_eq(gone.moves, { RESTORE })
		local other = run("snap_top", { maximized, text({ id = "43" }) })
		helpers.assert_eq(other.moves, { RESTORE })
		helpers.assert_eq(other.lines,
			{ "info " .. TAG .. " snap_top was dropped: another window became active meanwhile." })
	end)

	helpers.it("an action that names no zone is a programming error", function()
		local ok, err = pcall(run, "snap_nowhere", { text({}) })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(err), "window_placement: unknown action snap_nowhere")
	end)
end)
