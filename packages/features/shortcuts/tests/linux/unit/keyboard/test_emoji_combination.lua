--- tests/unit/shortcuts/keyboard/test_emoji_combination.lua

--- ==============================================================================
--- MODULE: The Emoji Combination Of The Desktop (Linux)
--- DESCRIPTION:
--- Super+. opens Ergopti's emoji picker from a fresh install, and goes back to
--- the desktop once its row is deleted (maintainer decision of 2026-12-30). The
--- defaults are the real manifest's; the presses are the ones the hook reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox

local SUPER = { key = ".", mods = { meta = true } }
-- A French keyboard types its period with Shift.
local FRENCH = { key = ".", mods = { meta = true, shift = true } }

--- Runs a body over the shipped defaults and the stored lines.
--- @param stored string Lines of [shortcuts.keyboard].
--- @param body function Receives press(detail) -> consumed, action run or nil.
local function with_config(stored, body)
	local path = os.tmpname()
	Sandbox.write_bytes(path, "[shortcuts.keyboard]\n" .. stored)
	local restore = helpers.keep_loaded({ "shortcuts.engine.keyboard_shortcuts", "settings.engine.paths",
		"gestures.engine.manager" })
	local ran
	package.loaded["settings.engine.paths"] = { config = function() return path end }
	package.loaded["gestures.engine.manager"] = {
		is_assignable = function() return true end,
		execute_action = function(action) ran = action end,
	}
	package.loaded["shortcuts.engine.keyboard_shortcuts"] = nil
	local ok, err = pcall(function()
		local Shortcuts = require("shortcuts.engine.keyboard_shortcuts")
		body(function(detail)
			ran = nil
			local queued
			local consumed = Shortcuts.consume(detail, { only_script = false,
				defer = function(fn) queued = fn; return true end })
			if queued then queued() end
			return consumed, ran
		end)
	end)
	restore()
	os.remove(path)
	if not ok then error(err, 0) end
end

helpers.describe("emoji combination: Super and the period", function()
	helpers.it("opens the picker of Ergopti from a fresh install, and keeps the desktop's closed", function()
		with_config("", function(press)
			helpers.assert_eq({ press(SUPER) }, { true, "emoji_picker" })
			helpers.assert_eq({ press(FRENCH) }, { true, "emoji_picker" }, "the period typed with Shift")
		end)
	end)

	helpers.it("goes to the desktop once its row is deleted", function()
		with_config('meta_period = "none"\n', function(press)
			for _, detail in ipairs({ SUPER, FRENCH }) do
				helpers.assert_eq({ press(detail) }, { false }, "nothing is kept from the desktop")
			end
		end)
	end)

	helpers.it("runs what the user put there instead", function()
		with_config('meta_period = "select_line"\nmeta_shift_period = "copy"\n', function(press)
			helpers.assert_eq({ press(SUPER) }, { true, "select_line" })
			helpers.assert_eq({ press(FRENCH) }, { true, "copy" }, "a shortcut that names Shift comes first")
		end)
	end)

	helpers.it("does not read Shift as part of any other key", function()
		with_config('meta_a = "copy"\nmeta_space = "copy"\n', function(press)
			for _, key in ipairs({ "A", " " }) do
				helpers.assert_eq({ press({ key = key, mods = { meta = true, shift = true } }) }, { false }, key)
				helpers.assert_eq({ press({ key = key, mods = { meta = true } }) }, { true, "copy" }, key)
			end
		end)
	end)
end)
