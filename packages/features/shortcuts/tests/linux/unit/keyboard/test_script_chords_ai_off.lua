--- tests/unit/shortcuts/keyboard/test_script_chords_ai_off.lua

--- ==============================================================================
--- MODULE: A script chord holding an AI action, AI off (ai-off-script-chords)
--- DESCRIPTION:
--- A script chord bound to an AI action is not armed while the AI is switched
--- off: AltGr+Enter reaches the application, and the keyboard map does not show
--- the chord as running. Switching the AI on arms it again without a reload, a
--- switch-off between the press and its tick runs nothing, and a chord holding
--- another action never depends on the AI switch.
---
--- ROOT CAUSE ENCODED:
--- The script chords never asked the AI action gate every other key layer asks,
--- so with the AI off the key was swallowed for an action that then refused it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox

local ENGINE = "ai.engine.prediction.engine"
local AI_ACTION = "llm_generate_prediction"
local AI_SLOT, PLAIN_SLOT = "script_altgr_enter", "script_altgr_backspace"
-- evdev codes of Enter and Backspace.
local KEY_ENTER, KEY_BACKSPACE = 28, 14

--- Runs a body over fresh script chords binding an AI action to AltGr+Enter,
--- with a stub prediction engine whose AI switch the body flips.
--- @param body function(chords: table, seen: table) seen.enabled is the switch.
local function with_chords(body)
	local names = { ENGINE, "settings.engine.paths", "gestures.engine.manager", "shortcuts.engine.script_chords" }
	local previous = {}
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	local path = os.tmpname()
	Sandbox.write_bytes(path, "[shortcuts.script_control]\n" .. AI_SLOT .. ' = "' .. AI_ACTION .. '"\n')
	local seen = { enabled = false, deferred = {}, executed = {} }
	package.loaded[ENGINE] = { is_enabled = function() return seen.enabled end }
	package.loaded["settings.engine.paths"] = { config = function() return path end }
	package.loaded["gestures.engine.manager"] = {
		is_assignable = function(id) return id == AI_ACTION or id == "script_reload" end,
		execute_action = function(action, binding) seen.executed[#seen.executed + 1] = action .. "@" .. binding end,
	}
	package.loaded["shortcuts.engine.script_chords"] = nil
	local ok, err = pcall(function()
		local chords = require("shortcuts.engine.script_chords")
		chords.init({
			is_paused = function() return false end,
			defer = function(fn) seen.deferred[#seen.deferred + 1] = fn return true end,
		})
		seen.press = function(code)
			return chords.on_key({ code = code, mods = { altgr = true }, prior_role = "altgr" })
		end
		seen.tick = function()
			local queued = seen.deferred
			seen.deferred = {}
			for _, fn in ipairs(queued) do fn() end
		end
		body(chords, seen)
	end)
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	os.remove(path)
	os.remove(path .. ".tmp")
	if not ok then error(err, 0) end
end

helpers.describe("Linux script chords with the AI off (ai-off-script-chords)", function()
	helpers.it("(ai-off-script-chords) leaves the chord to the application, then claims it once the AI is on", function()
		with_chords(function(chords, seen)
			helpers.assert_eq(seen.press(KEY_ENTER), false, "AI off: AltGr+Enter belongs to the application")
			helpers.assert_eq(#seen.deferred, 0, "nothing is queued")
			helpers.assert_eq(chords.slot_runs(AI_SLOT), false, "the chord is not shown as running")
			helpers.assert_eq(chords.get_action(AI_SLOT), AI_ACTION, "the assignment is kept")
			seen.enabled = true
			helpers.assert_eq(chords.slot_runs(AI_SLOT), true)
			helpers.assert_eq(seen.press(KEY_ENTER), true, "AI on: the chord is armed again")
			seen.tick()
			helpers.assert_eq(seen.executed, { AI_ACTION .. "@script__" .. AI_SLOT })
		end)
	end)

	helpers.it("(ai-off-script-chords) runs nothing when the AI is switched off before the tick", function()
		with_chords(function(_, seen)
			seen.enabled = true
			helpers.assert_eq(seen.press(KEY_ENTER), true)
			seen.enabled = false
			seen.tick()
			helpers.assert_eq(seen.executed, {}, "the switch-off revokes the queued action")
		end)
	end)

	helpers.it("(ai-off-script-chords) keeps a chord holding another action while the AI is off", function()
		with_chords(function(chords, seen)
			helpers.assert_eq(chords.slot_runs(PLAIN_SLOT), true)
			helpers.assert_eq(seen.press(KEY_BACKSPACE), true)
			seen.tick()
			helpers.assert_eq(seen.executed, { "script_reload@script__" .. PLAIN_SLOT })
		end)
	end)
end)
