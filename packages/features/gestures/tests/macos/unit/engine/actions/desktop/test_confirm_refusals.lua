--- tests/unit/gestures/engine/actions/desktop/test_confirm_refusals.lua

--- ==============================================================================
--- MODULE: Confirmation Placement and Refusals (macOS)
--- DESCRIPTION:
--- Where the question of a destructive action is shown, what each answer leaves
--- in the log, and what happens when the question cannot be asked at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local RecordingLogger = require("tests.support.gestures.recording_logger")

local TAG = "gestures.action_confirm"
local CONFIRM = "dialog.confirm_action.confirm"
local OWNED = {
	"gestures.engine.action_confirm", "core.ui.engine.dialog_util", "shortcuts.adapters.mouse_control",
	"platform.focus.window_info", "platform.focus.window_manager", "core.i18n.engine.i18n",
	"core.logger.engine.logger",
}

--- Loads the module over a second screen whose corner is not the origin.
--- @param body function fn(Confirm, world, log)
local function with_confirm(body)
	helpers.with_fresh_modules(OWNED, function()
		local logger, log = RecordingLogger.new()
		local world = { alerts = {}, frame = { x = 100, y = 60, w = 1200, h = 900 }, activates = true }
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["platform.focus.window_info"] = { frontmost_application = function() return world.front end }
		package.loaded["platform.focus.window_manager"] = { activate = function() return world.activates end }
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key) return key end,
			format = function(key, value) return key .. ":" .. tostring(value) end,
		}
		package.loaded["shortcuts.adapters.mouse_control"] = {
			screen_frame_under_cursor = function() return world.frame end,
		}
		package.loaded["core.ui.engine.dialog_util"] = { alert = function(...)
			if world.raise then error(world.raise) end
			world.alerts[#world.alerts + 1] = table.pack(...)
		end }
		body(require("gestures.engine.action_confirm"), world, log)
	end)
end

helpers.describe("the question of a destructive action (macOS)", function()
	helpers.it("is a warning a third of the way down the screen under the pointer", function()
		with_confirm(function(Confirm, world)
			helpers.assert_eq(Confirm.is_pending(), false)
			helpers.assert_eq(Confirm.ask("Empty the trash", function() end), true)
			local alert = world.alerts[1]
			helpers.assert_eq({ alert[1], alert[2] }, { 700, 360 })
			helpers.assert_eq(alert[8], "warning")
		end)
	end)

	helpers.it("logs each answer with the action it answers", function()
		with_confirm(function(Confirm, world, log)
			Confirm.ask("Empty the trash", function() end)
			world.alerts[1][3](CONFIRM)
			log.assert_one("info", TAG, "Empty the trash", "confirmed")
			log.clear()
			Confirm.ask("Restart", function() end)
			world.alerts[2][3]("button.cancel")
			log.assert_one("info", TAG, "Restart", "at its confirmation")
		end)
	end)

	helpers.it("says which application could not get its focus back, and only then", function()
		with_confirm(function(Confirm, world, log)
			world.front = { pid = 7, bundle_id = "com.apple.Safari" }
			Confirm.ask("Force quit", function() end)
			world.alerts[1][3](CONFIRM)
			helpers.assert_eq(#log.at("info", TAG), 1, "a focus given back needs no line")
			log.clear()
			world.activates = false
			Confirm.ask("Force quit", function() end)
			world.alerts[2][3](CONFIRM)
			local lines = log.at("info", TAG)
			helpers.assert_eq(#lines, 2)
			helpers.assert_true(lines[2]:find("Force quit", 1, true) ~= nil and lines[2]:find("com.apple.Safari", 1, true) ~= nil)
		end)
	end)

	helpers.it("a late answer to an earlier question does not answer the one shown now", function()
		with_confirm(function(Confirm, world)
			local ran = {}
			Confirm.ask("first", function() ran[#ran + 1] = "first" end)
			world.alerts[1][3]("button.cancel")
			Confirm.ask("second", function() ran[#ran + 1] = "second" end)
			world.alerts[1][3](CONFIRM)
			helpers.assert_eq(ran, {})
			helpers.assert_eq(Confirm.is_pending(), true)
			world.alerts[2][3](CONFIRM)
			helpers.assert_eq(ran, { "second" })
		end)
	end)
end)

helpers.describe("a question that cannot be asked (macOS)", function()
	helpers.it("warns when another question is already shown", function()
		with_confirm(function(Confirm, _, log)
			Confirm.ask("first", function() end)
			helpers.assert_eq(Confirm.ask("second", function() end), false)
			log.assert_one("warn", TAG, "second")
		end)
	end)

	helpers.it("reports a pointer on no screen, and runs nothing", function()
		with_confirm(function(Confirm, world, log)
			world.frame = nil
			helpers.assert_eq(Confirm.ask("Restart", function() end), false)
			helpers.assert_eq(#world.alerts, 0)
			helpers.assert_eq(Confirm.is_pending(), false)
			log.assert_one("error", TAG, "Restart", "No screen")
		end)
	end)

	helpers.it("reports an alert that raises, and leaves the next question free", function()
		with_confirm(function(Confirm, world, log)
			world.raise = "no window server"
			helpers.assert_eq(Confirm.ask("Restart", function() error("must not run") end), false)
			log.assert_one("error", TAG, "Restart", "no window server")
			helpers.assert_eq(Confirm.is_pending(), false)
			world.raise = nil
			helpers.assert_eq(Confirm.ask("Restart", function() end), true)
		end)
	end)

	helpers.it("blames the caller that hands no action to run", function()
		with_confirm(function(Confirm, world)
			local ok, message = pcall(function() Confirm.ask("Restart", nil) end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(message:find("test_confirm_refusals.lua:%d+: .*on_confirmed must be a function") ~= nil, message)
			helpers.assert_eq(#world.alerts, 0)
		end)
	end)
end)
