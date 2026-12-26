--- tests/unit/shortcuts/engine/mouse_and_pixel/test_spotlight_overlay.lua

--- ==============================================================================
--- MODULE: Mouse Spotlight Overlay
--- DESCRIPTION:
--- What the user sees: a yellow ring around the cursor, a red cross in the
--- middle of every other screen, gone on a mouse move or after the duration.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.mouse_display_fixture")

local CROSS_OUTLINE = {
	{ 109.477, 24.624 }, { 119.376, 34.523 }, { 81.899, 72 }, { 119.376, 109.477 },
	{ 109.477, 119.376 }, { 72, 81.899 }, { 34.523, 119.376 }, { 24.624, 109.477 },
	{ 62.101, 72 }, { 24.624, 34.523 }, { 34.523, 24.624 }, { 72, 62.101 },
}

helpers.describe("spotlight drawing", function()
	helpers.it("rings the cursor in yellow and crosses the other screen in red", function()
		F.with_mouse(function(fx)
			helpers.assert_eq(fx.subject.spotlight_mouse(), true)
			helpers.assert_eq(#fx.canvases, 2)
			local ring, cross = fx.canvases[1], fx.canvases[2]
			helpers.assert_eq(ring.frame_given, { x = 178, y = 248, w = 144, h = 144 })
			helpers.assert_eq(ring[1], {
				type = "oval",
				fillColor = { red = 1, green = 0.85, blue = 0, alpha = 0.40 },
				strokeColor = { red = 1, green = 0.85, blue = 0, alpha = 0.9 },
				strokeWidth = 6,
				frame = { x = 12, y = 12, w = 120, h = 120 },
			})
			helpers.assert_eq(cross.frame_given, { x = 1889, y = 368, w = 144, h = 144 })
			local shape = cross[1]
			helpers.assert_eq({ shape.type, shape.closed, shape.action, shape.strokeWidth },
				{ "segments", true, "strokeAndFill", 6 })
			helpers.assert_eq(shape.fillColor, { red = 0.9, green = 0.1, blue = 0.05, alpha = 0.40 })
			helpers.assert_eq(shape.strokeColor, { red = 0.9, green = 0.1, blue = 0.05, alpha = 0.9 })
			helpers.assert_eq(#shape.coordinates, #CROSS_OUTLINE)
			for index, expected in ipairs(CROSS_OUTLINE) do
				local point = shape.coordinates[index]
				helpers.assert_true(math.abs(point.x - expected[1]) < 0.001
					and math.abs(point.y - expected[2]) < 0.001,
					"cross outline point " .. index .. " is " .. point.x .. ", " .. point.y)
			end
			for _, canvas in ipairs(fx.canvases) do
				helpers.assert_eq({ canvas.level_given, canvas.shown }, { 25, true })
			end
			helpers.assert_true(fx.logged("debug", "shown at (250, 320); 1 cross(es); 5.0s"))
			helpers.assert_eq(fx.spoken, { "accessibility.spotlight_shown" })
		end)
	end)

	helpers.it("crosses every screen but the cursor's", function()
		F.with_mouse(function(fx)
			fx.screens[3] = F.screen(11, { x = -800, y = 0, w = 800, h = 600 })
			helpers.assert_eq(fx.subject.spotlight_mouse(), true)
			helpers.assert_eq(#fx.canvases, 3)
			helpers.assert_true(fx.logged("debug", "2 cross(es)"))
		end)
	end)

	for _, case in ipairs({
		{ name = "no current screen", setup = function(fx) fx.current = nil end },
		{ name = "a raising current screen",
			setup = function(fx) fx.on_current_screen = function() error("gone") end end },
		{ name = "a current screen without identity",
			setup = function(fx) fx.current = { id = function() error("no id") end } end },
	}) do
		helpers.it("crosses every screen with " .. case.name, function()
			F.with_mouse(function(fx)
				case.setup(fx)
				helpers.assert_eq(fx.subject.spotlight_mouse(), true)
				helpers.assert_eq(#fx.canvases, 3)
			end)
		end)
	end
end)

helpers.describe("spotlight duration and dismissal", function()
	for _, case in ipairs({
		{ given = nil, delay = 5 }, { given = 0, delay = 5 }, { given = -2, delay = 5 },
		{ given = "2", delay = 5 }, { given = 0.5, delay = 0.5 }, { given = 8, delay = 8 },
	}) do
		helpers.it("lasts " .. case.delay .. "s for " .. tostring(case.given), function()
			F.with_mouse(function(fx)
				helpers.assert_eq(fx.subject.spotlight_mouse(case.given), true)
				helpers.assert_eq({ fx.timers[1].delay, fx.timers[2].delay }, { 0.05, case.delay })
				fx.timers[2].callback()
				helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
				for _, canvas in ipairs(fx.canvases) do
					helpers.assert_eq({ canvas.deleted, canvas.shown }, { 1, false })
				end
				helpers.assert_true(fx.logged("debug", "spotlight dismissed"))
				helpers.assert_true(not fx.logged("error", ""), "a normal dismissal reports no failure")
			end)
		end)
	end

	helpers.it("watches the mouse after the grace delay and ends on the first move", function()
		F.with_mouse(function(fx)
			fx.subject.spotlight_mouse()
			helpers.assert_eq(#fx.taps, 0, "a warp right before must not dismiss the overlay")
			fx.timers[1].callback()
			helpers.assert_eq(#fx.taps, 1)
			helpers.assert_eq({ fx.taps[1].types, fx.taps[1].enabled }, { { 5 }, true })
			helpers.assert_eq(fx.taps[1].callback(), false, "the move itself is not swallowed")
			helpers.assert_eq(fx.taps[1].enabled, false)
			helpers.assert_eq(fx.canvases[1].deleted, 1)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
		end)
	end)

	helpers.it("arms one watcher even when the grace timer fires twice", function()
		F.with_mouse(function(fx)
			fx.subject.spotlight_mouse()
			fx.timers[1].callback()
			fx.timers[1].callback()
			helpers.assert_eq(#fx.taps, 1)
		end)
	end)

	helpers.it("ignores late timers and moves once the overlay is gone or retained", function()
		F.with_mouse(function(fx)
			fx.subject.spotlight_mouse()
			fx.timers[1].callback()
			fx.canvases[1].delete_result = false
			helpers.assert_eq(fx.subject.pause_mouse_actions(), false)
			local deletions = fx.canvases[1].deleted
			fx.timers[2].callback()
			fx.taps[1].callback()
			helpers.assert_eq(fx.canvases[1].deleted, deletions,
				"a revoked overlay is settled by the lifecycle, not by its old events")
		end)
	end)

	helpers.it("runs a grace timer that fired while being scheduled", function()
		F.with_mouse(function(fx)
			fx.on_timer = function(handle, index) handle.fire_during_after = index == 1 end
			helpers.assert_eq(fx.subject.spotlight_mouse(), true)
			helpers.assert_eq(#fx.taps, 1)
		end)
	end)
end)

helpers.describe("spotlight duration and dismissal, part 2", function()
	helpers.it("replaces a running overlay instead of stacking a second one", function()
		F.with_mouse(function(fx)
			fx.subject.spotlight_mouse()
			helpers.assert_eq(fx.subject.spotlight_mouse(), true)
			helpers.assert_eq({ fx.canvases[1].shown, fx.canvases[2].shown,
				fx.canvases[3].shown, fx.canvases[4].shown }, { false, false, true, true })
		end)
	end)

	helpers.it("keeps a parent's overlay when the other parent is paused", function()
		F.with_mouse(function(fx)
			fx.subject.spotlight_mouse(1, "gestures")
			helpers.assert_eq(fx.subject.pause_mouse_actions(), true)
			helpers.assert_eq(fx.canvases[1].shown, true)
			helpers.assert_eq(fx.subject.has_pending_mouse_action("gestures"), true)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false)
			helpers.assert_eq(fx.subject.stop_mouse_actions("gestures"), true)
			helpers.assert_eq(fx.canvases[1].shown, false)
		end)
	end)
end)
