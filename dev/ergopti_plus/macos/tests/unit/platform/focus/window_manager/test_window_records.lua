--- tests/unit/platform/focus/window_manager/test_window_records.lua

--- ==============================================================================
--- MODULE: Window Records For The Direct Application Switch
--- DESCRIPTION:
--- The reads the application switch chooses from: complete records in the
--- system's order, one closing window skipped without losing the others, and a
--- refusal reported instead of raised.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local MODULE = "platform.focus.window_manager"
local object, raises, nothing = World.object, World.raises, World.nothing

local function with_manager(native, body)
	World.with_adapter(MODULE, { native = native }, body)
end

local function list_of(windows) return function() return windows end end

--- A window as the inventory reads it.
local function window(answers)
	local complete = { id = 1, application = object({ pid = 100 }), screen = object({ id = 5 }),
		isStandard = true, isMinimized = false }
	for name, answer in pairs(answers or {}) do complete[name] = answer end
	return object(complete)
end

helpers.describe("window manager: inventorying windows", function()
	helpers.it("keeps the front-to-back order and every field of a record", function()
		local front = window({ id = 11 })
		local back = window({ id = 12, application = nothing, screen = nothing, isStandard = nothing, isMinimized = true })
		with_manager({ window = { orderedWindows = list_of({ front, back }) } }, function(manager, reported)
			local records = manager.ordered_windows()
			helpers.assert_eq(#records, 2, "both windows")
			helpers.assert_true(rawequal(records[1].window, front) and rawequal(records[2].window, back), "their objects")
			records[1].window, records[2].window = nil, nil
			helpers.assert_eq(records[1], { id = 11, pid = 100, screen_id = 5, standard = true, minimized = false },
				"a complete window")
			helpers.assert_eq(records[2], { id = 12, standard = false, minimized = true },
				"a window without application or screen has neither identifier")
			helpers.assert_eq(reported(), {}, "nothing to report")
		end)
	end)

	helpers.it("skips only the window that closes while it is read", function()
		local shown = { window({ id = raises }), window({ id = 12 }) }
		with_manager({ window = { orderedWindows = list_of(shown) },
			application = { applicationForPID = function(pid)
				return pid == 100 and object({ allWindows = shown }) or nil
			end } }, function(manager, reported)
			for name, records in pairs({ ordered = manager.ordered_windows(), application = manager.application_windows(100) }) do
				helpers.assert_eq(#records, 1, name .. ": one window left")
				helpers.assert_eq(records[1].id, 12, name .. ": the readable one")
			end
			helpers.assert_eq(reported(), { "debug " .. MODULE, "debug " .. MODULE }, "each skip is traced")
			helpers.assert_eq(manager.application_windows(101), {}, "an application that quit has no window")
			helpers.assert_eq(reported(), {}, "a quit application is no error")
		end)
	end)

	helpers.it("answers an empty list when the system lists nothing, and reports a refusal", function()
		for _, case in ipairs({ { nothing, {} }, { raises, { "error " .. MODULE } } }) do
			with_manager({ window = { orderedWindows = case[1] },
				application = { applicationForPID = function() return object({ allWindows = case[1] }) end } },
				function(manager, reported)
					helpers.assert_eq(manager.ordered_windows(), {}, "no window on screen")
					helpers.assert_eq(reported(), case[2], "the screen's list")
					helpers.assert_eq(manager.application_windows(100), {}, "no window of the application")
					helpers.assert_eq(reported(), case[2], "the application's list")
				end)
		end
	end)

	helpers.it("blames the caller that passes no process identifier", function()
		with_manager({}, function(manager)
			local function careless_caller() manager.application_windows("100"); return true end
			local ok, message = pcall(careless_caller)
			helpers.assert_eq(ok, false, "text is no process identifier")
			helpers.assert_contains(message, "test_window_records.lua", "the error points at the caller")
			helpers.assert_contains(message, "pid must be a number", "the error says what is wrong")
		end)
	end)
end)

helpers.describe("window manager: who is in front", function()
	helpers.it("reads the focused window, the front process and its own process", function()
		with_manager({ window = { focusedWindow = function() return window({ id = 31 }) end },
			application = { frontmostApplication = function() return object({ pid = 77 }) end },
			processInfo = { processID = 999 } }, function(manager, reported)
			helpers.assert_eq(manager.focused_window_id(), 31, "the focused window")
			helpers.assert_eq(manager.frontmost_pid(), 77, "the front process")
			helpers.assert_eq(manager.own_pid(), 999, "this process")
			helpers.assert_eq(reported(), {}, "nothing to report")
		end)
	end)

	helpers.it("answers nil when nothing is in front, and reports a refusal", function()
		for _, case in ipairs({ { nothing, {} }, { raises, { "error " .. MODULE } } }) do
			with_manager({ window = { focusedWindow = case[1] }, application = { frontmostApplication = case[1] } },
				function(manager, reported)
					helpers.assert_nil(manager.focused_window_id(), "no focused window")
					helpers.assert_eq(reported(), case[2], "the focused window's report")
					helpers.assert_nil(manager.frontmost_pid(), "no front process")
					helpers.assert_eq(reported(), case[2], "the front process's report")
				end)
		end
	end)
end)

helpers.describe("window manager: focusing a record", function()
	helpers.it("trusts the record when the window cannot say whether it is minimized", function()
		for _, minimized in ipairs({ true, false }) do
			local steps = {}
			local chosen = object({ application = object({}), unminimize = function() steps[#steps + 1] = "unminimize" end,
				focus = function(self) steps[#steps + 1] = "focus"; return self end })
			with_manager({}, function(manager)
				helpers.assert_eq(manager.focus_window({ window = chosen, id = 1, minimized = minimized }), true, "focused")
				helpers.assert_eq(steps, minimized and { "unminimize", "focus" } or { "focus" },
					"restored only when the record says so")
			end)
		end
	end)

	helpers.it("answers false for a refusal and warns when the window raises", function()
		for _, case in ipairs({ { false, {} }, { nothing, {} }, { raises, { "warn " .. MODULE } } }) do
			with_manager({}, function(manager, reported)
				helpers.assert_eq(manager.focus_window({ window = window({ focus = case[1] }), id = 1 }), false, "not focused")
				helpers.assert_eq(reported(), case[2], "only a raising window is reported")
			end)
		end
	end)
end)
