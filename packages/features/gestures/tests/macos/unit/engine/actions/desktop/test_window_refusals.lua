--- tests/unit/gestures/engine/actions/desktop/test_window_refusals.lua

--- ==============================================================================
--- MODULE: Window Changes Refused (macOS)
--- DESCRIPTION:
--- What the actions that place the focused window answer, and name in the log,
--- when there is no window, when it cannot be read and when it refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local RecordingLogger = require("tests.support.gestures.recording_logger")

local TAG = "gestures.window_actions"
local OWNED = { "gestures.engine.window_actions", "gestures.adapters.focused_window", "core.logger.engine.logger" }

--- Loads the module over one answer of the focused-window adapter.
--- @param focused table { ok, window_or_error }
--- @param body function fn(Window, log)
local function with_window(focused, body)
	helpers.with_fresh_modules(OWNED, function()
		local logger, log = RecordingLogger.new()
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["gestures.adapters.focused_window"] = { get = function() return focused[1], focused[2] end }
		body(require("gestures.engine.window_actions"), log)
	end)
end

--- A window whose every change answers one value.
local function window(answer)
	local function change() return answer end
	return {
		screen = function() return { frame = function() return { x = 0, y = 0, w = 1000, h = 800 } end } end,
		size = function() return { w = 400, h = 300 } end,
		setFrame = change, setTopLeft = change, minimize = change, moveOneScreenWest = change, moveOneScreenEast = change,
	}
end

local LABELS = { center_window = "Center the window", minimize_window = "Minimize the window",
	window_screen_left = "Window to the screen on the left", window_screen_right = "Window to the screen on the right",
	snap_top_left = "snap_top_left" }

helpers.describe("the focused window refuses a change (macOS)", function()
	helpers.it("every action answers false and the log names what was refused", function()
		for action, label in pairs(LABELS) do
			for _, answer in ipairs({ "refused", "nothing" }) do
				local value = nil
				if answer == "refused" then value = false end
				with_window({ true, window(value) }, function(Window, log)
					helpers.assert_eq(Window.ACTIONS[action](), false, action)
					log.assert_one("error", TAG, label .. " was refused")
				end)
			end
		end
	end)

	helpers.it("every action answers true and logs nothing once applied", function()
		for action in pairs(LABELS) do
			with_window({ true, window("the window") }, function(Window, log)
				helpers.assert_eq(Window.ACTIONS[action](), true, action)
				log.assert_silent(TAG)
			end)
		end
	end)

	helpers.it("a change that raises is reported with its reason", function()
		with_window({ true, window(true) }, function(Window, log)
			helpers.assert_eq(Window.apply("Tile", function() error("window gone") end), false)
			log.assert_one("error", TAG, "Tile was refused", "window gone")
		end)
	end)
end)

helpers.describe("no focused window to change (macOS)", function()
	local function must_not_run() error("must not run") end

	helpers.it("a lookup that failed is reported with its reason", function()
		with_window({ false, "accessibility denied" }, function(Window, log)
			helpers.assert_eq(Window.apply("Tile", must_not_run), false)
			log.assert_one("error", TAG, "Tile", "lookup failed", "accessibility denied")
		end)
	end)

	helpers.it("no window at all is no error", function()
		for _, nothing in ipairs({ { true, nil }, { true, false } }) do
			with_window(nothing, function(Window, log)
				helpers.assert_eq(Window.apply("Tile", must_not_run), false)
				log.assert_silent(TAG)
			end)
		end
	end)
end)
