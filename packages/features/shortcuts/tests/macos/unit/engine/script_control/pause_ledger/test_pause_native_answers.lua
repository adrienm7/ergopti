--- tests/unit/shortcuts/engine/script_control/pause_ledger/test_pause_native_answers.lua

--- ==============================================================================
--- MODULE: Script Control Native Answers
--- DESCRIPTION:
--- What the remapper answers out of turn changes nothing: an answer after a
--- rejection, or a request that raises once it already answered. The pending
--- transition keeps its latest intent and its timer until it settles.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")





-- ===================================
-- ===================================
-- ======= 1/ Scenario Helpers =======
-- ===================================
-- ===================================

local function started(scenario)
	Desk.run(function(desk)
		desk.start()
		desk.clear()
		desk.forget_logs()
		scenario(desk)
	end)
end





-- ======================================
-- ======================================
-- ======= 2/ Out Of Turn Answers =======
-- ======================================
-- ======================================

helpers.describe("script control: answers the remapper gives out of turn", function()
	helpers.it("ignores an answer that follows the rejection of the request", function()
		started(function(desk)
			desk.fail["remapper.pause"] = "false"
			desk.sc.pause_all()
			desk.turn()
			helpers.assert_eq(desk.sc.is_paused(), false)
			desk.answer(true, "late")
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_eq(desk.count("keymap.pause"), 0)
		end)
	end)

	helpers.it("waits for the native resume when a pause request raises after answering", function()
		started(function(desk)
			desk.fail["gestures.suspend"] = "false"
			local pause = desk.karabiner.pause
			desk.karabiner.pause = function(callback)
				pause(callback)
				callback(true, "paused")
				error("raised after answering", 0)
			end
			desk.sc.pause_all()
			desk.turn()
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), true)
			helpers.assert_eq(desk.logged("error", "settled state preserved"), false)
			desk.answer(true, "back")
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
		end)
	end)

	helpers.it("waits for the native pause when a resume request raises after answering", function()
		started(function(desk)
			desk.pause()
			desk.fail["gestures.resume"] = "false"
			local resume = desk.karabiner.resume
			desk.karabiner.resume = function(callback)
				resume(callback)
				callback(true, "resumed")
				error("raised after answering", 0)
			end
			desk.forget_logs()
			desk.sc.resume_all()
			desk.turn()
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), true)
			helpers.assert_eq(desk.logged("error", "settled state preserved"), false)
			desk.answer(true, "back")
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
			helpers.assert_eq(desk.sc.is_paused(), true)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 3/ Pending Intent =======
-- =================================
-- =================================

helpers.describe("script control: intent while a transition is pending", function()
	helpers.it("keeps the last of a pause, a resume and a pause", function()
		started(function(desk)
			desk.sc.pause_all()
			desk.turn()
			desk.sc.resume_all()
			desk.sc.pause_all()
			desk.answer(true, "paused")
			desk.turn()
			helpers.assert_eq(desk.sc.is_paused(), true)
			helpers.assert_eq(desk.count("remapper.resume"), 0)
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
		end)
	end)

	helpers.it("toggles against the queued intent, not the running transition", function()
		started(function(desk)
			desk.pause()
			desk.sc.resume_all()
			desk.turn()
			desk.sc.pause_all()
			desk.sc.toggle()
			desk.answer(true, "resumed")
			desk.turn()
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_eq(desk.sc.is_pause_transition_pending(), false)
		end)
	end)

	helpers.it("applies a chord change made while paused once the remapper resumed", function()
		started(function(desk)
			local slot = "script_altgr_enter"
			local action = desk.sc.get_shortcut_actions()[slot]
			desk.pause()
			desk.sc.set_chords_enabled(false)
			desk.resume()
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_nil(desk.sc.capture_action_delivery_guard(desk.sc.BINDING_PREFIX .. slot, action),
				"the chords are now off")
		end)
	end)

	helpers.it("holds the native request timer only until it has run", function()
		started(function(desk)
			local pending = setmetatable({}, { __mode = "v" })
			hs.timer.doAfter = function(_, callback)
				local timer = { run = callback }
				pending[1] = timer
				return timer
			end
			desk.sc.pause_all()
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_true(pending[1] ~= nil, "an unheld timer would be collected before it fires")
			local run = pending[1].run
			run()
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_nil(pending[1], "a fired timer is released")
			desk.answer(true, "paused")
			helpers.assert_eq(desk.sc.is_paused(), true)
		end)
	end)
end)
