--- tests/unit/gestures/engine/actions/desktop/test_speech_reports.lua

--- ==============================================================================
--- MODULE: Reading Aloud and Hidden Files Reported (macOS)
--- DESCRIPTION:
--- What the user is told and what the log keeps of a reading started, stopped,
--- refused or left without a selection. The text read never reaches the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local RecordingLogger = require("tests.support.gestures.recording_logger")

local TAG = "gestures.speech_actions"
local OWNED = { "gestures.engine.speech_actions", "gestures.adapters.speech", "gestures.adapters.hidden_files",
	"shortcuts.engine.actions.text", "core.ui.engine.notifications", "core.i18n.engine.i18n", "core.logger.engine.logger" }

--- Loads the module over one selection and one voice.
--- @param world table { selection, speaks, speaking, pressed, started }
--- @param body function fn(Speech, log)
local function with_speech(world, body)
	world.notices, world.spoken, world.stops = {}, {}, 0
	helpers.with_fresh_modules(OWNED, function()
		local logger, log = RecordingLogger.new()
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
		package.loaded["core.ui.engine.notifications"] = { notify = function(text)
			world.notices[#world.notices + 1] = text
		end }
		package.loaded["gestures.adapters.hidden_files"] = { press = function() return world.pressed end }
		package.loaded["gestures.adapters.speech"] = {
			is_speaking = function() return world.speaking == true end,
			stop = function() world.stops = world.stops + 1 end,
			speak = function(text) world.spoken[#world.spoken + 1] = text; return world.speaks end,
		}
		package.loaded["shortcuts.engine.actions.text"] = { read_copied_selection = function(_, on_text, on_empty)
			if world.selection then on_text(world.selection) else on_empty() end
			return world.started
		end }
		body(require("gestures.engine.speech_actions"), log)
	end)
end

helpers.describe("reading the selection aloud (macOS)", function()
	helpers.it("logs the length of the text, never the text", function()
		local world = { selection = "mot de passe", speaks = true, started = true }
		with_speech(world, function(Speech, log)
			helpers.assert_eq(Speech.speak_selection("gestures"), true)
			helpers.assert_eq(world.spoken, { "mot de passe" })
			log.assert_one("info", TAG, "12 byte")
			helpers.assert_nil(log.at("info", TAG)[1]:find("passe", 1, true))
			helpers.assert_eq(world.notices, {})
		end)
	end)

	helpers.it("does not claim a reading the voice refused", function()
		with_speech({ selection = "Bonjour", speaks = false, started = true }, function(Speech, log)
			Speech.speak_selection("gestures")
			log.assert_silent(TAG)
		end)
	end)

	helpers.it("answers whether the selection could be asked for", function()
		with_speech({ started = false }, function(Speech)
			helpers.assert_eq(Speech.speak_selection("gestures"), false)
		end)
	end)

	helpers.it("says that nothing is selected, for a blank selection too", function()
		for _, case in ipairs({ { selection = false }, { selection = " \t\n" } }) do
			with_speech({ selection = case.selection, started = true }, function(Speech, log)
				Speech.speak_selection("gestures")
				log.assert_one("info", TAG, "nothing is selected")
			end)
		end
		local world = { started = true }
		with_speech(world, function(Speech)
			Speech.speak_selection("gestures")
			helpers.assert_eq(world.notices, { "system_actions.speak_no_selection" })
		end)
	end)

	helpers.it("logs a reading the user stopped", function()
		local world = { speaking = true, selection = "Bonjour", started = true }
		with_speech(world, function(Speech, log)
			helpers.assert_eq(Speech.speak_selection("gestures"), true)
			helpers.assert_eq({ world.stops, #world.spoken }, { 1, 0 })
			log.assert_one("info", TAG, "stopped")
		end)
	end)
end)

helpers.describe("showing the hidden files (macOS)", function()
	helpers.it("reports a shortcut that could not be pressed, and only that", function()
		with_speech({ pressed = true }, function(Speech, log)
			helpers.assert_eq(Speech.hidden_files_toggle(), true)
			log.assert_silent(TAG)
		end)
		with_speech({ pressed = false }, function(Speech, log)
			helpers.assert_eq(Speech.hidden_files_toggle(), false)
			log.assert_one("error", TAG, "hidden_files_toggle", "Finder")
		end)
	end)
end)
