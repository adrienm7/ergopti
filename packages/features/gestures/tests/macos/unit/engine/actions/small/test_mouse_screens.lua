--- tests/unit/gestures/engine/actions/small/test_mouse_screens.lua

--- ==============================================================================
--- MODULE: The Pointer, its Screen and its Buttons
--- DESCRIPTION:
--- The mouse adapter over fake displays: where the pointer is, which screen is
--- under it and its frame, on one and several screens, with and without the
--- direct answer of Hammerspoon; moving the pointer; and a held button.
--- ==============================================================================

local helpers = require("tests.helpers")

local LOG_TAG = "shortcuts.adapters.mouse_control"

--- @return table A screen answering its id and its full frame.
local function screen(id, frame)
	return { id = function() return id end, fullFrame = function() return frame end }
end

-- A main screen, one on its right and lower, one on its left, at negative places.
local MAIN = screen(1, { x = 0, y = 0, w = 100, h = 80 })
local RIGHT = screen(2, { x = 100, y = 20, w = 200, h = 60 })
local LEFT = screen(3, { x = -50, y = -10, w = 50, h = 40 })
local DESK = { MAIN, RIGHT, LEFT }

local function raises() error("no display server") end

--- Runs body with the real adapter over a fake desk.
--- @param desk table { at, screens, current, buttons }: at and screens are values
--- or functions; current, when set, is Hammerspoon's direct answer.
--- @param body function fn(mouse, world)
local function with_mouse(desk, body)
	helpers.with_stub_scope({ "shortcuts.adapters.mouse_control", "core.logger.engine.logger" }, function()
		local world = { errors = {}, moves = {}, listed = 0 }
		local logger = helpers.make_logger_stub()
		logger.error = function(tag, format, ...)
			world.errors[#world.errors + 1] = tag .. ": " .. string.format(format, ...)
		end
		package.loaded["core.logger.engine.logger"] = logger
		local function answer(value) if type(value) == "function" then return value() end return value end
		body(helpers.load_with_stubs("shortcuts.adapters.mouse_control", {
			mouse = {
				absolutePosition = function(to)
					if to ~= nil then
						world.moves[#world.moves + 1] = to
						if desk.lands then return desk.lands(to) end
						return to
					end
					return answer(desk.at)
				end,
				getCurrentScreen = desk.current,
			},
			screen = { allScreens = function()
				world.listed = world.listed + 1
				return answer(desk.screens)
			end },
			eventtap = { checkMouseButtons = function() return answer(desk.buttons) end },
		}), world)
	end)
end

--- @return boolean Whether the one error names the call and the native failure.
local function reported_once(world, call)
	return #world.errors == 1 and world.errors[1]:find(LOG_TAG .. ": " .. call, 1, true) == 1
		and world.errors[1]:find("no display server", 1, true) ~= nil
end

helpers.describe("the pointer is read and moved", function()
	helpers.it("reads its place, zero for what is missing", function()
		for _, case in ipairs({
			{ at = { x = -12.5, y = 40 }, x = -12.5, y = 40 },
			{ at = { x = "7", y = "8" }, x = 7, y = 8 },
			{ at = { x = 5 }, x = 5, y = 0 },
			{ at = { y = 5 }, x = 0, y = 5 },
			{ at = 7, x = 0, y = 0 },
			{ at = nil, x = 0, y = 0 },
		}) do
			with_mouse({ at = case.at }, function(mouse, world)
				helpers.assert_eq(mouse.getPos(), { x = case.x, y = case.y })
				helpers.assert_eq(world.errors, {})
			end)
		end
		with_mouse({ at = raises }, function(mouse, world)
			helpers.assert_eq(mouse.getPos(), { x = 0, y = 0 })
			helpers.assert_true(reported_once(world, "getPos()"))
		end)
	end)

	helpers.it("moves it only to a real place", function()
		with_mouse({}, function(mouse, world)
			local nan, huge = 0 / 0, math.huge
			for _, value in ipairs({ "left", nan, huge, -huge, {} }) do
				helpers.assert_eq(mouse.setPos(value, 5), false)
				helpers.assert_eq(mouse.setPos(5, value), false)
			end
			helpers.assert_eq(mouse.setPos(nil, 5), false)
			helpers.assert_eq(mouse.setPos(5, nil), false)
			helpers.assert_eq(world.moves, {}, "nothing is asked of the system")
			helpers.assert_eq(mouse.setPos("10", "-20"), true)
			helpers.assert_eq(world.moves, { { x = 10, y = -20 } })
		end)
	end)

	helpers.it("believes the place read back, within a point", function()
		local nan = 0 / 0
		for _, case in ipairs({
			{ lands = { x = 10.9, y = 20 }, moved = true }, { lands = { x = 10, y = 19.1 }, moved = true },
			{ lands = { x = "10", y = "20" }, moved = true },
			{ lands = { x = 11, y = 20 }, moved = false }, { lands = { x = 9, y = 20 }, moved = false },
			{ lands = { x = 10, y = 21 }, moved = false }, { lands = { x = 10, y = 19 }, moved = false },
			{ lands = { x = 10 }, moved = false }, { lands = { y = 20 }, moved = false },
			{ lands = { x = nan, y = 20 }, moved = false }, { lands = { x = 10, y = nan }, moved = false },
			{ lands = 10, moved = false }, { lands = "raise", moved = false },
		}) do
			with_mouse({ lands = function()
				if case.lands == "raise" then raises() end
				return case.lands
			end }, function(mouse)
				helpers.assert_eq(mouse.setPos(10, 20), case.moved, helpers.inspect(case.lands))
			end)
		end
	end)
end)

helpers.describe("the monitors are counted and measured", function()
	helpers.it("counts them, zero when they cannot be read", function()
		for _, case in ipairs({ { { MAIN }, 1 }, { DESK, 3 }, { {}, 0 }, { 5, 0 }, { nil, 0 } }) do
			with_mouse({ screens = case[1] }, function(mouse, world)
				helpers.assert_eq(mouse.getMonitorCount(), case[2] or 0)
				helpers.assert_eq(world.errors, {})
			end)
		end
		with_mouse({ screens = raises }, function(mouse, world)
			helpers.assert_eq(mouse.getMonitorCount(), 0)
			helpers.assert_true(reported_once(world, "getMonitorCount()"))
		end)
	end)

	helpers.it("answers the edges of the one asked for", function()
		with_mouse({ screens = DESK }, function(mouse)
			helpers.assert_eq(mouse.getMonitorBounds(1), { left = 0, top = 0, right = 100, bottom = 80 })
			helpers.assert_eq(mouse.getMonitorBounds("2"), { left = 100, top = 20, right = 300, bottom = 80 })
			helpers.assert_eq(mouse.getMonitorBounds(3), { left = -50, top = -10, right = 0, bottom = 30 })
		end)
	end)

	helpers.it("answers an empty rectangle for what it cannot measure", function()
		local empty = { left = 0, top = 0, right = 0, bottom = 0 }
		with_mouse({ screens = DESK }, function(mouse, world)
			for _, index in ipairs({ 0, -1, 1.5, math.huge, -math.huge, 0 / 0, "main", {} }) do
				helpers.assert_eq(mouse.getMonitorBounds(index), empty)
			end
			helpers.assert_eq(mouse.getMonitorBounds(nil), empty)
			helpers.assert_eq(world.listed, 0, "an impossible index asks nothing of the system")
			helpers.assert_eq(mouse.getMonitorBounds(4), empty)
			helpers.assert_eq(world.listed, 1)
			helpers.assert_eq(world.errors, {})
		end)
		for _, screens in ipairs({ 7, { screen(1, nil) }, { screen(1, 7) }, { screen(1, {}) } }) do
			with_mouse({ screens = screens }, function(mouse, world)
				helpers.assert_eq(mouse.getMonitorBounds(1), empty)
				helpers.assert_eq(world.errors, {})
			end)
		end
		with_mouse({ screens = raises }, function(mouse, world)
			helpers.assert_eq(mouse.getMonitorBounds(1), empty)
			helpers.assert_true(reported_once(world, "getMonitorBounds()"))
		end)
	end)
end)

-- Where the pointer is, and the screen that holds it: an edge belongs to the
-- screen that starts there, never to the one that ends there.
local PLACES = {
	{ x = 50, y = 40, on = MAIN }, { x = 0, y = 0, on = MAIN }, { x = 99.9, y = 79.9, on = MAIN },
	{ x = 100, y = 40, on = RIGHT }, { x = 100, y = 20, on = RIGHT }, { x = 299.9, y = 79.9, on = RIGHT },
	{ x = -0.1, y = 0, on = LEFT }, { x = -50, y = -10, on = LEFT }, { x = -1, y = 29.9, on = LEFT },
	{ x = 100, y = 19.9 }, { x = 300, y = 40 }, { x = 200, y = 80 }, { x = 50, y = 80 },
	{ x = 50, y = -0.1 }, { x = -50.1, y = 0 }, { x = -1, y = 30 }, { x = -1, y = -10.1 },
}

helpers.describe("the screen under the pointer is found by its place", function()
	helpers.it("on several screens, edges included", function()
		for _, place in ipairs(PLACES) do
			with_mouse({ at = place, screens = DESK }, function(mouse, world)
				local where = place.x .. "," .. place.y
				helpers.assert_eq(mouse.screen_id_under_cursor(), place.on and place.on.id(), where)
				helpers.assert_eq(mouse.screen_frame_under_cursor(), place.on and place.on.fullFrame(), where)
				helpers.assert_eq(world.errors, {})
			end)
		end
	end)

	helpers.it("on a single screen", function()
		with_mouse({ at = { x = 10, y = 10 }, screens = { MAIN } }, function(mouse)
			helpers.assert_eq(mouse.screen_id_under_cursor(), 1)
			helpers.assert_eq(mouse.screen_frame_under_cursor(), { x = 0, y = 0, w = 100, h = 80 })
		end)
	end)

	helpers.it("passing over a screen without a frame", function()
		with_mouse({ at = { x = 10, y = 10 }, screens = { screen(9, nil), screen(8, 7), MAIN } }, function(mouse, world)
			helpers.assert_eq(mouse.screen_id_under_cursor(), 1)
			helpers.assert_eq(mouse.screen_frame_under_cursor(), MAIN.fullFrame())
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("the first one when two screens mirror each other", function()
		local mirror = screen(7, { x = 0, y = 0, w = 60, h = 60 })
		with_mouse({ at = { x = 10, y = 10 }, screens = { MAIN, mirror } }, function(mouse)
			helpers.assert_eq(mouse.screen_id_under_cursor(), 1)
			helpers.assert_eq(mouse.screen_frame_under_cursor(), MAIN.fullFrame())
		end)
	end)

	helpers.it("nowhere when the pointer or the screens cannot be read", function()
		for _, desk in ipairs({ { screens = DESK }, { at = 7, screens = DESK }, { at = { x = 1, y = 1 } },
			{ at = { x = 1, y = 1 }, screens = false } }) do
			with_mouse(desk, function(mouse, world)
				helpers.assert_eq(mouse.screen_id_under_cursor(), nil)
				helpers.assert_eq(mouse.screen_frame_under_cursor(), nil)
				helpers.assert_eq(world.errors, {}, "an unreadable place is no failure")
			end)
		end
	end)

	helpers.it("a native failure is reported by the call that met it", function()
		for _, call in ipairs({ "screen_id_under_cursor", "screen_frame_under_cursor" }) do
			with_mouse({ at = raises, screens = DESK }, function(mouse, world)
				helpers.assert_eq(mouse[call](), nil)
				helpers.assert_true(reported_once(world, call .. "()"))
			end)
		end
	end)
end)

helpers.describe("Hammerspoon's direct answer comes first", function()
	helpers.it("whatever the place of the pointer", function()
		with_mouse({ at = { x = 10, y = 10 }, screens = DESK, current = function() return RIGHT end }, function(mouse, world)
			helpers.assert_eq(mouse.screen_id_under_cursor(), 2)
			helpers.assert_eq(mouse.screen_frame_under_cursor(), { x = 100, y = 20, w = 200, h = 60 })
			helpers.assert_eq(world.listed, 0)
		end)
	end)

	helpers.it("and the place decides when it answers none", function()
		with_mouse({ at = { x = 10, y = 10 }, screens = DESK, current = function() return nil end }, function(mouse, world)
			helpers.assert_eq(mouse.screen_id_under_cursor(), 1)
			helpers.assert_eq(mouse.screen_frame_under_cursor(), MAIN.fullFrame())
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("a frame without a size is no frame", function()
		for _, frame in ipairs({ 7, {}, { w = 10 }, { h = 10 }, { w = 0, h = 10 }, { w = 10, h = 0 },
			{ w = -1, h = 10 }, { w = 10, h = -1 }, { w = "wide", h = 10 }, { w = 10, h = "high" } }) do
			with_mouse({ current = function() return screen(1, frame) end }, function(mouse, world)
				helpers.assert_eq(mouse.screen_frame_under_cursor(), nil, helpers.inspect(frame))
				helpers.assert_eq(world.errors, {})
			end)
		end
		with_mouse({ current = function() return screen(1, { w = 0.5, h = 0.5 }) end }, function(mouse)
			helpers.assert_eq(mouse.screen_frame_under_cursor(), { x = 0, y = 0, w = 0.5, h = 0.5 })
		end)
	end)
end)

helpers.describe("a held mouse button is seen", function()
	helpers.it("whichever it is, and only when it is held", function()
		for _, case in ipairs({ { {}, false }, { { left = true }, true }, { { right = true }, true },
			{ { [3] = true }, true }, { { left = false, right = false }, false }, { { left = 1 }, false },
			{ { left = false, middle = true }, true } }) do
			with_mouse({ buttons = case[1] }, function(mouse, world)
				helpers.assert_eq(mouse.any_button_down(), case[2], helpers.inspect(case[1]))
				helpers.assert_eq(world.errors, {})
			end)
		end
	end)

	helpers.it("one that cannot be read counts as held, reported once until it is read again", function()
		local desk = { buttons = raises }
		with_mouse(desk, function(mouse, world)
			helpers.assert_eq(mouse.any_button_down(), true)
			helpers.assert_eq(mouse.any_button_down(), true)
			helpers.assert_true(reported_once(world, "any_button_down()"))
			desk.buttons = {}
			helpers.assert_eq(mouse.any_button_down(), false)
			desk.buttons = 7
			helpers.assert_eq(mouse.any_button_down(), true)
			helpers.assert_eq(mouse.any_button_down(), true)
			helpers.assert_eq(#world.errors, 2)
			helpers.assert_contains(world.errors[2], "mouse button state unavailable")
		end)
	end)
end)
