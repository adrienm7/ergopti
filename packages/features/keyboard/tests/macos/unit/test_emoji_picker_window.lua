--- tests/unit/keyboard/test_emoji_picker_window.lua

--- ==============================================================================
--- MODULE: Emoji Picker Window Test (macOS driver)
--- DESCRIPTION:
--- The macOS host of the emoji picker over stubbed native owners: the page
--- receives the state file and the names in the user's language, the emoji
--- picked is typed into the application the picker was opened from once the
--- window closed, and the recent emojis are written for the next opening.
--- ==============================================================================

local helpers = require("tests.helpers")
local SessionWindow = require("tests.support.session_window_fixture")

--- Runs `run` with the picker's window over stubbed native owners.
--- @param run function Receives the window module and the recorded context.
local function with_window(run)
	local context = { lines = {}, timers = {}, typed = {}, activated = 0, files = {}, front = true }
	helpers.provide_timings()
	SessionWindow.with_window("keyboard.ui.emoji_picker", {
		size = { width = 560, height = 600 },
		stubs = {
			["hotstrings.engine.expander.utils"] = {
				emit_text = function(text)
					context.typed[#context.typed + 1] = text
					if context.failure then error(context.failure, 0) end
					return not context.refused and #text
				end,
			},
			["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
				return function(_, ...) context.lines[#context.lines + 1] = { level, ... } end
			end }),
			["core.events.timer_scheduler"] = {
				after = function(seconds, fn) context.timers[#context.timers + 1] = { seconds = seconds, fn = fn }; return {} end,
			},
			["core.fs.adapters.file_system"] = {
				write = function(path, text) context.path = path; context.files[path] = text; return true end,
			},
			["core.fs.engine.file_head"] = {
				read = function(path)
					if path:find("/data/locales/", 1, true) then return "the names" end
					return context.files[path], not context.files[path] and "absent" or nil
				end,
			},
			["platform.focus.running_application"] = {
				frontmost = function()
					return context.front and { activate = function() context.activated = context.activated + 1 end } or nil
				end,
			},
		},
	}, context, run)
end

--- Opens the picker and returns the state its page receives.
local function opened(window, context)
	helpers.assert_eq(window.open(), true)
	context.callbacks[#context.callbacks]({ body = "ready" })
	return SessionWindow.last_state(context, "receiveEmojiPicker")
end

helpers.describe("emoji picker window (macOS)", function()
	helpers.it("types the emoji into the application it was opened from, once closed", function()
		with_window(function(window, context)
			local state = opened(window, context)
			helpers.assert_eq(context.bridge, "emoji_picker_bridge")
			helpers.assert_eq(context.geometry, "emoji_picker", "the shared manifest sizes the window")
			helpers.assert_eq(state.names, "the names")
			context.callbacks[1]({ body = { action = "pick", session = state.session, emoji = "🐱", recents = { "🐱" } } })
			helpers.assert_eq(context.views[1].deleted, 1, "the window closes first")
			helpers.assert_eq(context.activated, 1, "the application the user came from comes forward")
			helpers.assert_eq(#context.typed, 0, "nothing is typed before the focus is back")
			helpers.assert_true(context.timers[1].seconds > 0)
			context.timers[1].fn()
			helpers.assert_eq(context.typed, { "🐱" })
			helpers.assert_contains(context.path, "/emoji_picker.json")
			helpers.assert_eq(opened(window, context).recents, { "🐱" }, "the next window opens on it")
		end)
	end)

	helpers.it("says in the log that the emoji was not typed, and why", function()
		for _, case in ipairs({ { why = "false", refused = true }, { why = "no event source", failure = "no event source" } }) do
			with_window(function(window, context)
				context.refused, context.failure = case.refused, case.failure
				local state = opened(window, context)
				context.callbacks[1]({ body = { action = "pick", session = state.session, emoji = "🐱", recents = {} } })
				context.lines = {}
				context.timers[1].fn()
				helpers.assert_eq(context.typed, { "🐱" })
				helpers.assert_eq(context.lines[2], { "warn", "The emoji could not be typed: %s.", case.why })
			end)
		end
	end)

	helpers.it("keeps the window when no application was in front", function()
		with_window(function(window, context)
			context.front = false
			local state = opened(window, context)
			context.callbacks[1]({ body = { action = "pick", session = state.session, emoji = "🐱", recents = { "🐱" } } })
			helpers.assert_eq(context.views[1].deleted, 0)
			helpers.assert_eq(#context.timers, 0)
			helpers.assert_eq(SessionWindow.last_state(context, "receiveEmojiPicker").notice, "emoji_picker.refused")
		end)
	end)
end)
