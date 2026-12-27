--- tests/unit/gestures/engine/config/test_conflicts_notice.lua

--- ==============================================================================
--- MODULE: System Gesture Notice
--- DESCRIPTION:
--- One deferred warning per group: what the dialog says, what each answer does,
--- what is stored, and that every failure is logged and lets it show again.
--- ==============================================================================

local helpers = require("tests.helpers")

local DISMISSED = "gesture_conflict_dismissed.tap_2"
local SETTINGS, DISMISS = "<menu.gestures.open_settings>", "<gestures.system.dismiss>"

--- Loads the real notice over controlled dialog, storage, timer and launcher.
local function with_notice(body)
	local names = { "gestures.ui.conflict_notice", "core.ui.engine.dialog_util", "core.i18n.engine.i18n",
		"core.fs.adapters.storage", "core.timing.engine.deferred_work", "core.process.adapters.shell_runner",
		"core.logger.engine.logger" }
	helpers.with_fresh_modules(names, function()
		local env = { store = {}, timers = {}, dialogs = {}, opened = {}, errors = {}, modules = {},
			click = nil, open_answer = true, set_answer = true, schedule = "accept" }
		package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
			env.dialogs[#env.dialogs + 1] = { ... }
			if env.dialog_raises then error("dialog broke") end
			return env.click
		end }
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end }
		package.loaded["core.fs.adapters.storage"] = {
			get = function(key, default)
				if env.store[key] == nil then return default end
				return env.store[key]
			end,
			set = function(key, value)
				if env.set_answer == true then env.store[key] = value end
				return env.set_answer
			end,
		}
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, callback, label)
			if env.schedule == "raise" then error("no timer") end
			if env.schedule ~= "accept" then return env.schedule end
			env.timers[#env.timers + 1] = { delay = delay, run = callback, label = label }
			return true
		end }
		package.loaded["core.process.adapters.shell_runner"] = { open = function(url)
			env.opened[#env.opened + 1] = url
			return env.open_answer
		end }
		local logger = helpers.make_logger_stub()
		logger.error = function(module_name, fmt, ...)
			env.modules[#env.modules + 1] = module_name
			env.errors[#env.errors + 1] = string.format(fmt, ...)
		end
		package.loaded["core.logger.engine.logger"] = logger
		env.notice = require("gestures.ui.conflict_notice")
		--- Shows the warning and runs the deferred work it scheduled.
		function env.present()
			env.notice.show({ key = "tap_2", msg = "Both react.", url = "settings://pane" })
			local timer = table.remove(env.timers, 1)
			if timer then timer.run() end
			return timer
		end
		body(env)
	end)
end

local WARNING = { key = "tap_2", msg = "Both react.", url = "settings://pane" }

helpers.describe("system gesture notice", function()
	helpers.it("defers one labeled warning with both answers", function()
		with_notice(function(env)
			helpers.assert_eq(env.notice.show(WARNING), true)
			helpers.assert_eq(env.notice.show(WARNING), true)
			helpers.assert_eq(#env.timers, 1)
			helpers.assert_eq(env.timers[1].delay, 0)
			helpers.assert_eq(env.timers[1].label, "gesture_conflict_notice.show")
			helpers.assert_eq(#env.dialogs, 0)
			table.remove(env.timers, 1).run()
			helpers.assert_eq(env.dialogs, { {
				"<menu.gestures.conflict_title>", "Both react.", SETTINGS, DISMISS, "warning" } })
			helpers.assert_eq(env.errors, {})
			helpers.assert_eq(#env.opened, 0)
			helpers.assert_nil(env.store[DISMISSED])
			helpers.assert_eq(env.notice.show(WARNING), true)
			helpers.assert_eq(#env.timers, 1, "a closed dialog can come back")
		end)
	end)

	helpers.it("opens the pane of the warning, and says when it could not", function()
		with_notice(function(env)
			env.click = SETTINGS
			env.present()
			helpers.assert_eq(env.opened, { "settings://pane" })
			helpers.assert_eq(env.errors, {})
			helpers.assert_nil(env.store[DISMISSED])
			env.open_answer = false
			env.present()
			helpers.assert_eq(env.errors, { "System gesture settings could not open." })
			helpers.assert_eq(env.modules, { "gesture_conflict_notice" })
		end)
	end)

	helpers.it("stores a dismissal and then stays silent", function()
		with_notice(function(env)
			env.click = DISMISS
			env.present()
			helpers.assert_eq(env.store[DISMISSED], true)
			helpers.assert_eq(env.errors, {})
			helpers.assert_eq(env.notice.show(WARNING), true)
			helpers.assert_eq(#env.timers, 0)
			helpers.assert_eq(#env.dialogs, 1)
			helpers.assert_eq(#env.opened, 0)
		end)
	end)
end)

helpers.describe("system gesture notice failures", function()
	helpers.it("says when the dismissal could not be saved, and asks again", function()
		with_notice(function(env)
			env.click, env.set_answer = DISMISS, "full disk"
			env.present()
			helpers.assert_eq(env.errors, { "Gesture conflict dismissal could not be saved." })
			env.present()
			helpers.assert_eq(#env.dialogs, 2)
		end)
	end)

	helpers.it("shows nothing when the group was dismissed before the deferred run", function()
		with_notice(function(env)
			env.notice.show(WARNING)
			env.store[DISMISSED] = true
			env.timers[1].run()
			helpers.assert_eq(#env.dialogs, 0)
			helpers.assert_eq(env.errors, {})
		end)
	end)

	helpers.it("logs a failing dialog and can show the warning again", function()
		with_notice(function(env)
			env.dialog_raises = true
			env.present()
			helpers.assert_eq(#env.errors, 1)
			helpers.assert_true(env.errors[1]:find("^System gesture warning failed: .*dialog broke") ~= nil, env.errors[1])
			env.dialog_raises = false
			env.present()
			helpers.assert_eq(#env.dialogs, 2)
		end)
	end)

	helpers.it("reports a warning that could not be scheduled and retries it later", function()
		for _, refusal in ipairs({ "raise", false, "later" }) do
			with_notice(function(env)
				env.schedule = refusal
				helpers.assert_eq(env.notice.show(WARNING), false, tostring(refusal))
				env.schedule = "accept"
				helpers.assert_eq(env.notice.show(WARNING), true, tostring(refusal))
				helpers.assert_eq(#env.timers, 1, tostring(refusal))
			end)
		end
	end)
end)
