--- tests/unit/gestures/engine/actions/test_pointer_spotlight_lifetime.lua

--- ==============================================================================
--- MODULE: Pointer Spotlight Lifetime (Linux)
--- DESCRIPTION:
--- What is drawn, when it is removed and what survives a replaced or refused
--- spotlight, with the overlay, the timers and the X11 tools scripted.
--- ==============================================================================

local helpers = require("tests.helpers")
local capture = require("tests.support.logger_capture")
local Display = require("core.ui.engine.display_server")
local Shell = require("core.process.adapters.shell_runner")

local SPOTLIGHT = "gestures.engine.pointer_spotlight"
local TAG = "gestures.pointer_spotlight"
local MONITORS = "Monitors: 2\n 0: +*a 100/1x100/1+0+0  a\n 1: +b 100/1x100/1+100+0  b\n"

local function world_of()
	local world = { timers = {}, hides = 0, shows = 0, x = 10, y = 10 }
	local function timer(kind, delay, fn)
		local handle = { kind = kind, delay = delay, fn = fn, cancels = 0 }
		world.timers[#world.timers + 1] = handle
		return handle
	end
	world.scheduler = {
		after = function(delay, fn) return timer("after", delay, fn) end,
		every = function(delay, fn) return timer("every", delay, fn) end,
		cancel = function(handle) handle.cancels = handle.cancels + 1 end,
	}
	world.overlay = {
		is_available = function() return world.available ~= false end,
		show = function(shapes) world.shows = world.shows + 1; world.shapes = shapes; return world.refuses ~= true end,
		hide = function() world.hides = world.hides + 1 end,
		pointer = function() return world.x, world.y end,
	}
	return world
end

--- Runs `body` with an X11 session and a fresh spotlight module.
--- @return table lines
local function with_spotlight(world, body)
	Display._set_for_test(Display.X11, "")
	Shell._set_runner(function(cmd)
		if cmd:find("xrandr", 1, true) then return world.monitors or MONITORS end
		if cmd:find("getmouselocation", 1, true) then return "X=10\nY=10\n" end
		return true
	end)
	local ok, lines = pcall(capture, function()
		local Spotlight = helpers.load_module(SPOTLIGHT)
		Spotlight._set_deps_for_test({ overlay = function() return world.overlay end,
			scheduler = function() return world.scheduler end })
		body(Spotlight)
		Spotlight._set_deps_for_test(nil)
	end)
	Shell._reset_runner()
	Display._set_for_test(nil, nil)
	if not ok then error(lines, 0) end
	return lines
end





-- =====================================
-- =====================================
-- ======= 1/ Plan and moves ===========
-- =====================================
-- =====================================

helpers.describe("pointer spotlight: what is drawn", function()
	helpers.it("uses the look Windows and macOS use", function()
		local Spotlight = helpers.load_module(SPOTLIGHT)
		helpers.assert_eq(Spotlight.STYLE, {
			ring_radius = 60, stroke = 6, padding = 12, fill_alpha = 0.40, stroke_alpha = 0.9,
			cross_arm_half = 60, cross_arm_width = 14,
			ring_color = { red = 1, green = 0.85, blue = 0 },
			cross_color = { red = 0.9, green = 0.1, blue = 0.05 },
		})
		local shapes = Spotlight.plan({ { x = 0, y = 0, w = 100, h = 100 } }, 500, 500)
		helpers.assert_eq(shapes, {
			{ kind = "ring", x = 500, y = 500, size = 144, style = Spotlight.STYLE },
			{ kind = "cross", x = 50, y = 50, size = 144, style = Spotlight.STYLE },
		}, "a pointer off every monitor crosses them all")
		helpers.assert_eq(#Spotlight.plan({ { x = 0, y = 0, w = 100, h = 100 } }, 1, 1), 1)
	end)

	helpers.it("a move counts beyond 5 px on either axis in either direction", function()
		local moved = helpers.load_module(SPOTLIGHT).moved
		for _, delta in ipairs({ { 5, 0 }, { -5, 0 }, { 0, 5 }, { 0, -5 }, { 5, 5 } }) do
			helpers.assert_eq(moved(100, 200, 100 + delta[1], 200 + delta[2]), false)
		end
		for _, delta in ipairs({ { 6, 0 }, { -6, 0 }, { 0, 6 }, { 0, -6 } }) do
			helpers.assert_eq(moved(100, 200, 100 + delta[1], 200 + delta[2]), true)
		end
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Lifetime =================
-- =====================================
-- =====================================

helpers.describe("pointer spotlight: how long it stays", function()
	helpers.it("arms a 5 s timeout and a move watch 50 ms later, polled every 50 ms", function()
		local world = world_of()
		local lines = with_spotlight(world, function(Spotlight)
			helpers.assert_eq(Spotlight.is_active(), false)
			Spotlight.spotlight_mouse()
			helpers.assert_eq(Spotlight.is_active(), true)
			helpers.assert_eq({ world.timers[1].delay, world.timers[2].delay }, { 5, 0.05 })
			world.timers[2].fn()
			helpers.assert_eq({ world.timers[3].kind, world.timers[3].delay }, { "every", 0.05 })
			Spotlight.dismiss()
			helpers.assert_eq(Spotlight.is_active(), false)
			helpers.assert_eq(world.hides, 1)
			helpers.assert_eq({ world.timers[1].cancels, world.timers[2].cancels, world.timers[3].cancels }, { 1, 0, 1 },
				"the arming timer already ran")
			Spotlight.dismiss()
			helpers.assert_eq(world.hides, 1, "nothing shown, nothing hidden")
		end)
		helpers.assert_eq(lines, { "info " .. TAG .. " Spotlight shown at 10,10 on 2 monitor(s)." })
	end)

	helpers.it("a dismissal before arming cancels the arming timer", function()
		local world = world_of()
		with_spotlight(world, function(Spotlight)
			Spotlight.spotlight_mouse()
			Spotlight.dismiss()
			helpers.assert_eq({ world.timers[1].cancels, world.timers[2].cancels }, { 1, 1 })
		end)
	end)

	helpers.it("a second request replaces the first, whose late timers do nothing", function()
		local world = world_of()
		with_spotlight(world, function(Spotlight)
			Spotlight.spotlight_mouse()
			world.timers[2].fn()
			local old_timeout, old_arm, old_poll = world.timers[1], world.timers[2], world.timers[3]
			Spotlight.spotlight_mouse()
			helpers.assert_eq(world.hides, 1)
			local armed = #world.timers
			old_timeout.fn(); old_arm.fn()
			world.x = 500
			old_poll.fn()
			helpers.assert_eq(Spotlight.is_active(), true)
			helpers.assert_eq(#world.timers, armed, "a stale arming timer watches nothing")
			helpers.assert_eq(world.hides, 1)
		end)
	end)

end)

helpers.describe("pointer spotlight: what cannot be read or drawn", function()
	helpers.it("an unreadable pointer neither starts the watch nor dismisses", function()
		local world = world_of()
		with_spotlight(world, function(Spotlight)
			Spotlight.spotlight_mouse()
			world.x = nil
			world.timers[2].fn()
			helpers.assert_eq(#world.timers, 2, "no watch without a starting point")
			world.x = 10
			Spotlight.spotlight_mouse()
			world.timers[4].fn()
			world.x = nil
			world.timers[5].fn()
			helpers.assert_eq(Spotlight.is_active(), true)
		end)
	end)

	helpers.it("unreadable monitors remove the old spotlight and draw none", function()
		local world = world_of()
		local lines = with_spotlight(world, function(Spotlight)
			Spotlight.spotlight_mouse()
			world.monitors = ""
			Spotlight.spotlight_mouse()
			helpers.assert_eq(Spotlight.is_active(), false)
			helpers.assert_eq({ world.shows, world.hides }, { 1, 1 })
		end)
		helpers.assert_eq(lines[#lines],
			"error gestures.pointer_warp spotlight_mouse: RandR listed no active monitor (is xrandr installed?).")
	end)

	helpers.it("without GTK it says so, and a refused window is not an active spotlight", function()
		local world = world_of()
		world.available = false
		local lines = with_spotlight(world, function(Spotlight)
			Spotlight.spotlight_mouse()
			helpers.assert_eq({ world.shows, #world.timers, Spotlight.is_active() }, { 0, 0, false })
		end)
		helpers.assert_eq(lines,
			{ "error " .. TAG .. " spotlight_mouse: GTK 3 through lgi is needed to draw the overlay." })
		world = world_of()
		world.refuses = true
		lines = with_spotlight(world, function(Spotlight)
			Spotlight.spotlight_mouse()
			helpers.assert_eq({ world.shows, #world.timers, Spotlight.is_active() }, { 1, 0, false })
		end)
		helpers.assert_eq(lines, {})
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Real owners ==============
-- =====================================
-- =====================================

helpers.describe("pointer spotlight: the overlay and timer it uses by default", function()
	local OVERLAY, TIMERS = "core.ui.adapters.spotlight_overlay", "core.events.timer_scheduler"

	--- Shows one spotlight through the modules the daemon loads.
	local function shows_through_the_daemon_modules(prepare)
		local world = world_of()
		local saved_overlay, saved_timers = package.loaded[OVERLAY], package.loaded[TIMERS]
		package.loaded[OVERLAY], package.loaded[TIMERS] = world.overlay, world.scheduler
		local ok, err = pcall(with_spotlight, world, function()
			local Spotlight = helpers.load_module(SPOTLIGHT)
			prepare(Spotlight)
			Spotlight.spotlight_mouse()
			helpers.assert_eq({ world.shows, #world.timers }, { 1, 2 })
			Spotlight.dismiss()
		end)
		package.loaded[OVERLAY], package.loaded[TIMERS] = saved_overlay, saved_timers
		if not ok then error(err, 0) end
	end

	helpers.it("as loaded", function()
		shows_through_the_daemon_modules(function() end)
	end)

	helpers.it("after a test restored them", function()
		shows_through_the_daemon_modules(function(Spotlight) Spotlight._set_deps_for_test(nil) end)
	end)

	helpers.it("replacing the owners removes a shown spotlight first", function()
		local world = world_of()
		with_spotlight(world, function(Spotlight)
			Spotlight.spotlight_mouse()
			Spotlight._set_deps_for_test(nil)
			helpers.assert_eq({ world.hides, Spotlight.is_active() }, { 1, false })
		end)
	end)
end)
