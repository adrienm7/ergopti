--- tests/unit/gestures/engine/actions/small/test_app_switch_choice.lua

--- ==============================================================================
--- MODULE: Which Window a Switch Reaches
--- DESCRIPTION:
--- The direct application switch over desks of windows: the order it tries, what
--- it never tries, what it answers when nothing can be reached, and what its log
--- says of each case.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.app_switch_desk")

local window = Desk.window
local FRONT, OTHER, THIRD, OWN = Desk.FRONT, Desk.OTHER, Desk.THIRD, Desk.OWN
local LEFT, RIGHT = Desk.LEFT_SCREEN, Desk.RIGHT_SCREEN
local LOG_TAG = "gestures.app_switch"

--- Declares one test over a desk.
--- @param name string
--- @param desk table See Desk.with_desk; it may be changed while the test runs.
--- @param body function fn(switch, focused, logged)
local function it(name, desk, body)
	helpers.it(name, function()
		helpers.with_fresh_modules({ "core.logger.engine.logger" }, function()
			local lines = {}
			local logger = helpers.make_logger_stub()
			for _, level in ipairs({ "debug", "info", "warn", "error" }) do
				logger[level] = function(tag, format, ...)
					lines[#lines + 1] = level .. " " .. tag .. ": " .. string.format(format, ...)
				end
			end
			package.loaded["core.logger.engine.logger"] = logger
			--- @return boolean Whether a line of that level names every text.
			local function logged(level, ...)
				for _, line in ipairs(lines) do
					local all = line:find(level .. " " .. LOG_TAG .. ": ", 1, true) == 1
					for _, text in ipairs({ ... }) do all = all and line:find(text, 1, true) ~= nil end
					if all then return true end
				end
				return false
			end
			Desk.with_desk(desk, function(focused)
				body(require("gestures.engine.app_switch"), focused, logged, lines)
			end)
		end)
	end)
end

--- @return table A desk whose windows all refuse the focus, so that every try is seen.
local function refusing(desk)
	for _, record in ipairs(desk.windows) do record.refuses_focus = true end
	return desk
end

--- @return table Two applications behind the frontmost one, on two screens.
local function mixed_desk(cursor_screen)
	return { front = FRONT, cursor_screen = cursor_screen, windows = {
		window(11, FRONT, LEFT), window(21, OTHER, RIGHT), window(31, THIRD, LEFT), window(22, OTHER, LEFT),
		window(91, OWN, LEFT), window(32, THIRD, RIGHT), window(12, FRONT, RIGHT),
		window(41, 404, LEFT, { minimized = true }), window(42, 404, LEFT, { standard = false }),
		{ id = 43, screen_id = LEFT, standard = true, minimized = false },
	} }
end

helpers.describe("the order a switch tries", function()
	it("the most recent application first, through each of its windows", refusing(mixed_desk(LEFT)),
		function(switch, focused, logged)
			helpers.assert_eq(switch.previous_app("all_screens"), false)
			helpers.assert_eq(focused, { 21, 22, 31, 32 })
			helpers.assert_true(logged("warn", "Window 21", "application 202", "refused focus"))
			helpers.assert_true(logged("info", "Nothing to switch to", "previous application, all_screens"))
		end)

	it("the least recent application first", refusing(mixed_desk(LEFT)), function(switch, focused, logged)
		helpers.assert_eq(switch.least_recent_app(), false)
		helpers.assert_eq(focused, { 31, 32, 21, 22 })
		helpers.assert_true(logged("info", "Nothing to switch to", "least recent application"))
	end)

	it("only the windows of the screen under the pointer", refusing(mixed_desk(LEFT)), function(switch, focused, logged)
		helpers.assert_eq(switch.previous_app("this_screen"), false)
		helpers.assert_eq(focused, { 31, 22 })
		helpers.assert_true(logged("info", "previous application, this_screen"))
	end)

	it("the first window that takes the focus ends it", mixed_desk(RIGHT), function(switch, focused, logged)
		helpers.assert_eq(switch.previous_app(switch.SCOPE_THIS_SCREEN), true)
		helpers.assert_eq(switch.previous_app(switch.SCOPE_ALL_SCREENS), true)
		helpers.assert_eq(switch.least_recent_app(), true)
		helpers.assert_eq(focused, { 21, 21, 31 })
		helpers.assert_true(logged("debug", "previous application, this_screen", "application 202", "window 21"))
		helpers.assert_true(logged("debug", "least recent application", "application 303", "window 31"))
		helpers.assert_eq(logged("info", "Nothing"), false)
	end)
end)

helpers.describe("a switch with nowhere to go", function()
	it("does nothing with the pointer on no screen", mixed_desk(nil), function(switch, focused, logged)
		helpers.assert_eq(switch.previous_app("this_screen"), false)
		helpers.assert_eq(focused, {})
		helpers.assert_true(logged("debug", "on no screen"))
		helpers.assert_eq(logged("info", "Nothing"), false)
		helpers.assert_eq(switch.previous_app("all_screens"), true, "every screen needs no pointer")
	end)

	it("does nothing alone on the desk", { front = FRONT, windows = { window(11, FRONT, LEFT) } },
		function(switch, focused, logged)
			helpers.assert_eq(switch.previous_app("all_screens"), false)
			helpers.assert_eq(switch.least_recent_app(), false)
			helpers.assert_eq(focused, {})
			helpers.assert_true(logged("info", "Nothing to switch to"))
		end)

	it("refuses to guess who is in front, or who it is itself", mixed_desk(LEFT), function(switch, focused, logged, lines)
		local manager = package.loaded["platform.focus.window_manager"]
		local real = { frontmost_pid = manager.frontmost_pid, own_pid = manager.own_pid }
		for _, name in ipairs({ "frontmost_pid", "own_pid" }) do
			for _, answer in ipairs({ "none", "101" }) do
				lines[1] = nil
				manager[name] = function() if answer ~= "none" then return answer end end
				helpers.assert_eq(switch.previous_app("all_screens"), false)
				helpers.assert_true(logged("warn", "Cannot identify the frontmost application"))
				for index = #lines, 1, -1 do lines[index] = nil end
			end
			manager[name] = real[name]
		end
		helpers.assert_eq(focused, {})
	end)

	it("an unknown scope is a programming error, at the caller's line", mixed_desk(LEFT), function(switch, focused)
		for _, scope in ipairs({ "", "everywhere", false }) do
			local ok, err = pcall(function()
				switch.previous_app(scope)
				return "reached"
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "app_switch: unknown scope '" .. tostring(scope) .. "'")
			helpers.assert_contains(err, "test_app_switch_choice.lua")
		end
		helpers.assert_eq(focused, {})
	end)
end)

--- @return table A desk of windows of the active application, made in the order of their ids.
local function cycle_desk(focused, ids)
	local desk = { front = FRONT, focused = focused, windows = { window(99, OTHER, LEFT) } }
	for _, id in ipairs(ids) do desk.windows[#desk.windows + 1] = window(id, FRONT, LEFT) end
	return desk
end

helpers.describe("the windows of the active application are cycled", function()
	it("forward from the focused one, once round", refusing(cycle_desk(53, { 54, 51, 53, 52 })),
		function(switch, focused, logged)
			helpers.assert_eq(switch.app_window(1), false)
			helpers.assert_eq(focused, { 54, 51, 52 }, "never back to the focused window")
			helpers.assert_true(logged("info", "Nothing to switch to", "next window"))
		end)

	it("backward from the focused one, once round", refusing(cycle_desk(52, { 54, 51, 53, 52 })),
		function(switch, focused, logged)
			helpers.assert_eq(switch.app_window(-1), false)
			helpers.assert_eq(focused, { 51, 54, 53 })
			helpers.assert_true(logged("info", "Nothing to switch to", "previous window"))
		end)

	it("from the first window when a panel is focused", refusing(cycle_desk(7, { 53, 51, 52 })), function(switch, focused)
		helpers.assert_eq(switch.app_window(1), false)
		helpers.assert_eq(focused, { 51, 52, 53 })
	end)

	it("from the last window backward when a panel is focused", refusing(cycle_desk(7, { 53, 51, 52 })),
		function(switch, focused)
			helpers.assert_eq(switch.app_window(-1), false)
			helpers.assert_eq(focused, { 53, 52, 51 })
		end)

	it("two windows alternate", cycle_desk(51, { 51, 52 }), function(switch, focused)
		helpers.assert_eq(switch.app_window(1), true)
		helpers.assert_eq(switch.app_window(-1), true)
		helpers.assert_eq(focused, { 52, 52 })
	end)

	it("a single window has nowhere to go", cycle_desk(51, { 51 }), function(switch, focused, logged)
		helpers.assert_eq(switch.app_window(1), false)
		helpers.assert_eq(focused, {})
		helpers.assert_true(logged("debug", "Application 101", "1 window(s)"))
		helpers.assert_eq(logged("info", "Nothing"), false)
	end)

	it("a window without a usable identity is not cycled", { front = FRONT, focused = 51, windows = {
		window(51, FRONT, LEFT), window("52", FRONT, LEFT), window(nil, FRONT, LEFT),
		window(53, FRONT, LEFT, { minimized = true }), window(54, FRONT, LEFT, { standard = false }),
	} }, function(switch, focused)
		helpers.assert_eq(switch.app_window(1), false)
		helpers.assert_eq(focused, {})
	end)
end)

helpers.describe("the cycle does not depend on how the windows are stacked", function()
	for _, ids in ipairs({ { 51, 53, 52, 54 }, { 54, 53, 52, 51 }, { 52, 54, 51, 53 }, { 51, 52, 53, 54 } }) do
		it("front to back " .. table.concat(ids, " "), refusing(cycle_desk(51, ids)), function(switch, focused)
			helpers.assert_eq(switch.app_window(1), false)
			helpers.assert_eq(focused, { 52, 53, 54 })
		end)
	end
end)

helpers.describe("a cycle that must not start", function()
	it("without a frontmost application", cycle_desk(51, { 51, 52 }), function(switch, focused, logged)
		local manager = package.loaded["platform.focus.window_manager"]
		for _, answer in ipairs({ false, "101" }) do
			manager.frontmost_pid = function() return answer or nil end
			manager.application_windows = function() return { window(51, FRONT, LEFT), window(52, FRONT, LEFT) } end
			helpers.assert_eq(switch.app_window(1), false)
			helpers.assert_true(logged("info", "No frontmost application"))
		end
		helpers.assert_eq(focused, {})
	end)

	it("on this runtime, or without knowing itself", cycle_desk(51, { 51, 52 }), function(switch, focused, logged, lines)
		local manager = package.loaded["platform.focus.window_manager"]
		for _, answer in ipairs({ FRONT, "909", false }) do
			manager.own_pid = function() return answer or nil end
			helpers.assert_eq(switch.app_window(1), false)
			helpers.assert_true(logged("info", "cannot be cycled safely"))
			for index = #lines, 1, -1 do lines[index] = nil end
		end
		helpers.assert_eq(focused, {})
	end)

	it("by anything but one step", cycle_desk(51, { 51, 52, 53 }), function(switch, focused)
		for _, step in ipairs({ 0, 2, -2, "1", false }) do
			local ok, err = pcall(function()
				switch.app_window(step)
				return "reached"
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "app_switch.app_window: step must be 1 or -1, got " .. tostring(step))
			helpers.assert_contains(err, "test_app_switch_choice.lua")
		end
		helpers.assert_eq(focused, {})
	end)
end)
