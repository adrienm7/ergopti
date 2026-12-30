--- tests/support/hotstrings/typography_screen.lua

--- ==============================================================================
--- MODULE: Typography Screen (macOS tests)
--- DESCRIPTION:
--- The real keymap eventtap with the real typography layer and its shipped data.
--- A small screen applies every key the tap lets through and every edit it sends,
--- so a case reads what the application shows.
--- ==============================================================================

local helpers = require("tests.helpers")
local KeymapWorld = require("tests.support.hotstrings.keymap_typing_world")

local KEYCODE_BACKSPACE, KEYCODE_LEFT = 51, 123
local IDLE_SECONDS = 4
local M = {}

local SETTINGS = { active = true, apostrophe = true, quotes = true, spaces = true, ellipsis = true,
	dashes = true, language = "fr" }

local function drop_last(text, count)
	for _ = 1, count do text = text:gsub("[%z\1-\127\194-\244][\128-\191]*$", "") end
	return text
end

--- Runs a case in a world where typography is on.
--- @param options table { app = display name, secure = boolean, settings = changes }
--- @param body function(screen) `screen` types and answers what the application shows;
---   pause() waits; window(), arrow(), shortcut() and click() move the caret.
function M.with(options, body)
	KeymapWorld.with({ secure = options.secure, on_restore = function()
		require("hotstrings.engine.dynamic.typography.typography_settings")._reset_for_tests()
	end }, function(w)
		local TextSender = require("platform.input.text_sender")
		local original = TextSender.focusedAppIdentity
		TextSender.focusedAppIdentity = function() return "com.example.app", options.app or "Notes" end
		local settings = {}
		for name, value in pairs(SETTINGS) do settings[name] = value end
		for name, value in pairs(options.settings or {}) do settings[name] = value end
		helpers.assert_eq(w.keymap.set_typography_settings(settings), true)
		local screen, seen = "", 0
		local function apply(consumed, typed)
			if consumed ~= true then screen = typed(screen) end
			for index = seen + 1, #w.effects.emitted do
				local edit = w.effects.emitted[index]
				screen = drop_last(screen, edit.deletes) .. edit.text
			end
			seen = #w.effects.emitted
			return screen
		end
		local ok, err = xpcall(body, debug.traceback, {
			keymap = w.keymap, emitted = w.effects.emitted, wait = w.wait,
			type = function(text)
				for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
					apply(w.press(char), function(shown) return shown .. char end)
				end
				return screen
			end,
			-- Longer than the default hotstrings.idle_reset_seconds.
			pause = function() w.wait(IDLE_SECONDS) end,
			window = w.change_window,
			arrow = function() w.press("", KEYCODE_LEFT) end,
			shortcut = function() w.press("s", nil, { cmd = true }) end,
			click = function() w.keymap.note_click() end,
			backspace = function()
				return apply(w.press("\b", KEYCODE_BACKSPACE), function(shown) return drop_last(shown, 1) end)
			end,
		})
		TextSender.focusedAppIdentity = original
		if not ok then error(err, 0) end
	end)
end

return M
