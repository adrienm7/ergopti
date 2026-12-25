--- tests/unit/shortcuts/caps_word/test_reports.lua

--- ==============================================================================
--- MODULE: What CapsWord Is Told (Linux)
--- DESCRIPTION:
--- The daemon's own keystrokes never reach the hook, so the tap dances and the key
--- sequences tell the running CapsWord session what they do. The verdict on each
--- action is the shared corpus' (test_auto_off.lua).
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.keyboard.tap_dance_session")

local MANAGER = "shortcuts.engine.manager"
local CAPS = 58

--- Runs body with a session that records what it is told.
local function recording(body)
	local previous, told = package.loaded[MANAGER], {}
	package.loaded[MANAGER] = {
		caps_word_observe_action = function(action) told[#told + 1] = action end,
		caps_word_observe_control = function(key, detail) told[#told + 1] = { key, detail.mods } end,
	}
	local ok, err = pcall(body, told)
	package.loaded[MANAGER] = previous
	helpers.assert_true(ok, tostring(err))
end

helpers.describe("CapsWord: what the other owners tell it", function()
	helpers.it("(capsword-tap-dance) the action of each tap of a dance, never the key's single tap", function()
		local fields = require("tap_hold.engine.loader").tap_dance_fields()
		for _, action in ipairs({ "paste", "ctrl_backspace", "caps_word" }) do
			Session.with_session(Session.HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "select_all"\n'
				.. fields.taps[2] .. ' = "' .. action .. '"\n', function(drive)
				recording(function(told)
					drive({ { CAPS, 1, 0 }, { CAPS, 0, 60 }, { CAPS, 1, 120 }, { CAPS, 0, 180 }, { false, nil, 2000 } })
					helpers.assert_eq(told, { action })
				end)
			end)
		end
	end)

	helpers.it("(capsword-sequences) a chord posted again is a shortcut under its own modifiers", function()
		recording(function(told)
			require("shortcuts.engine.caps_word_auto_off").tell_chord({ "ctrl", "super" })
			helpers.assert_eq(told, { { "shortcut", { ctrl = true, meta = true } } })
		end)
	end)
end)
