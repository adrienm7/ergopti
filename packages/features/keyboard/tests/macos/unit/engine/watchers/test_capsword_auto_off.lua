--- tests/unit/keyboard/engine/watchers/test_capsword_auto_off.lua

--- ==============================================================================
--- MODULE: CapsWord Auto-Off Watcher Tests
--- DESCRIPTION:
--- Drives the CapsWord watcher with the [shortcuts.caps_word] settings: each
--- pointer kind ends CapsWord only while it is checked (the watcher used to end
--- it on any pointer event), a keystroke ends it only on a checked delimiter
--- typed as a character (Karabiner used to end it on the Space, Enter and Tab
--- keys whatever was typed), and the inactivity delay ends it from the
--- activation or the last keystroke, its timer torn down with the watcher.
--- ==============================================================================

local helpers = require("tests.helpers")

local Harness = require("tests.support.capsword_watcher_harness")

local NBSP = "\xC2\xA0"
local TOKEN, TYPES = Harness.TOKEN, Harness.TYPES
local fresh_harness, activate, pointer, key = Harness.fresh, Harness.activate, Harness.pointer, Harness.key
local assert_logged, timers_at = Harness.assert_logged, Harness.timers_at





-- ===================================
-- ===================================
-- ======= 2/ Pointer Kinds ==========
-- ===================================
-- ===================================

helpers.describe("CapsWord watcher: pointer kinds follow the settings", function()
	helpers.it("retries a refused pointer-motion clear on a subsequent click (capsword-click-retry)", function()
		local h = fresh_harness()
		activate(h)
		local variables = package.loaded["keyboard.adapters.karabiner.ke_variables"]
		local supersede = variables.supersede_capsword_activation
		variables.supersede_capsword_activation = function(callback)
			if h.supersede_calls == 0 then h.supersede_calls = 1; return false end
			return supersede(callback)
		end
		pointer(h, TYPES.mouseMoved)
		helpers.assert_true(h.active)
		h.callback({ getType = function() return TYPES.leftMouseDown end })
		helpers.assert_eq(#h.writers, 1, "a discrete click must retry the refused clear")
	end)
	helpers.it("accepts the first click after activation despite a recent inactive pointer event (capsword-activation-throttle)", function()
		local h = fresh_harness()
		pointer(h, TYPES.mouseMoved)
		helpers.assert_eq(h.supersede_calls, 1)
		activate(h)
		h.callback({ getType = function() return TYPES.leftMouseDown end })
		helpers.assert_eq(#h.writers, 1, "the first click must end the newly activated CapsWord")
	end)
	helpers.it("an older clear's late completion cannot mask a newer activation's delimiter (CWM-003)", function()
		local h = fresh_harness()
		activate(h)
		pointer(h, TYPES.mouseMoved)
		helpers.assert_eq(#h.writers, 1, "the pointer exit queues a clear whose completion is still pending")
		activate(h)
		key(h, " ")
		helpers.assert_eq(#h.writers, 2, "the new activation's delimiter queues its own clear")
		h.writers[1].callback(true, nil, h.writers[1].revision)
		helpers.assert_eq(h.capslock, { false }, "the late completion must not touch the newer activation's LED")
	end)
	helpers.it("pointer motion ends CapsWord only while it is checked", function()
		local h = fresh_harness({ [ "caps_word_pointer_pointer_motion" ] = false })
		activate(h)
		pointer(h, TYPES.mouseMoved)
		pointer(h, TYPES.scrollWheel)
		helpers.assert_eq(h.supersede_calls, 0, "unchecked pointer motion must leave CapsWord on")
		helpers.assert_true(h.active)
		pointer(h, TYPES.leftMouseDown)
		helpers.assert_eq(#h.writers, 1, "a checked left click still ends it")
		assert_logged(h, "pointer left_click")
	end)

	helpers.it("maps button 2 to the middle click and every other button to other buttons", function()
		local h = fresh_harness({ caps_word_pointer_middle_click = false })
		activate(h)
		pointer(h, TYPES.otherMouseDown, 2)
		helpers.assert_eq(h.supersede_calls, 0, "an unchecked middle click must leave CapsWord on")
		pointer(h, TYPES.otherMouseDown, 4)
		helpers.assert_eq(#h.writers, 1, "a back or forward button is an other button")

		local other = fresh_harness({ caps_word_pointer_other_buttons = false })
		activate(other)
		pointer(other, TYPES.otherMouseDown, 3)
		helpers.assert_eq(other.supersede_calls, 0, "an unchecked other button must leave CapsWord on")
		pointer(other, TYPES.otherMouseDown, 2)
		helpers.assert_eq(#other.writers, 1, "the middle button keeps its own setting")
	end)

	helpers.it("the bare-touch hook is a gesture kind", function()
		local h = fresh_harness({ caps_word_pointer_gesture = false })
		activate(h)
		h.clock = h.clock + 1
		h.touch({ { pathIndex = 1 } })
		pointer(h, TYPES.gesture)
		helpers.assert_eq(h.supersede_calls, 0, "an unchecked gesture must leave CapsWord on")
		local checked = fresh_harness()
		activate(checked)
		checked.clock = checked.clock + 1
		checked.touch({ { pathIndex = 1 } })
		helpers.assert_eq(#checked.writers, 1, "a checked gesture ends it")
		helpers.assert_eq(#checked.pads, 0, "the gestures engine already reads the trackpad")
	end)

	-- Gestures is off by default: the gestures engine then reads no trackpad, and
	-- a finger that neither clicked nor moved left CapsWord on (field, 2026-12-23).
	helpers.it("a finger laid on the trackpad ends CapsWord at once with Gestures off (capsword-touch-gestures-off)", function()
		local h = fresh_harness({ gestures_off = true })
		helpers.assert_eq(#h.pads, 0, "nothing is read while CapsWord is off")
		activate(h)
		helpers.assert_eq(#h.pads, 1, "the trackpad is read while it is on")
		helpers.assert_eq(h.pads[1].running, true)
		h.clock = h.clock + 1
		h.pads[1].frame({ { pathIndex = 3 } })
		helpers.assert_eq(h.active, false, "the landing ends it")
		helpers.assert_eq(h.capslock[#h.capslock], false, "Caps Lock goes off at once")
		helpers.assert_eq(h.pads[1].running, true, "a watcher is never stopped inside its own frame")
		for _, handle in ipairs(timers_at(h, 0)) do handle.callback() end
		helpers.assert_eq(h.pads[1].running, false, "the trackpad is released once it is over")
		h.pads[1].frame({ { pathIndex = 4 } })
		helpers.assert_eq(#h.writers, 1, "a late frame does nothing")
	end)

	helpers.it("a finger already resting ends nothing until it lands again; a second one does (capsword-resting-finger)", function()
		for _, second in ipairs({ "again", "beside" }) do
			local h = fresh_harness({ gestures_off = true })
			activate(h)
			h.clock = h.clock + 0.01
			h.pads[1].frame({ { pathIndex = 1 } })
			h.clock = h.clock + 5
			h.pads[1].frame({ { pathIndex = 1 } })
			helpers.assert_eq(h.active, true, "the resting finger is not a touch")
			if second == "again" then
				h.pads[1].frame({})
				h.pads[1].frame({ { pathIndex = 1 } })
			else
				h.pads[1].frame({ { pathIndex = 1 }, { pathIndex = 2 } })
			end
			helpers.assert_eq(h.active, false, second)
		end
	end)

	helpers.it("every other end releases the trackpad, and an unchecked touch leaves CapsWord on", function()
		local h = fresh_harness({ gestures_off = true })
		activate(h)
		key(h, " ", { code = 49 })
		for _, handle in ipairs(timers_at(h, 0)) do handle.callback() end
		helpers.assert_eq(h.pads[1].running, false, "a delimiter")
		activate(h)
		h.watchers.stop_gesture_watcher(h.watcher)
		for _, handle in ipairs(timers_at(h, 0)) do handle.callback() end
		helpers.assert_eq(h.pads[2].running, false, "the watcher's stop")
		local off = fresh_harness({ gestures_off = true, caps_word_pointer_gesture = false })
		activate(off)
		off.clock = off.clock + 1
		off.pads[1].frame({ { pathIndex = 1 } })
		helpers.assert_eq(off.active, true)
	end)

	helpers.it("watches keystrokes too, so a delimiter needs no Karabiner exit", function()
		local h = fresh_harness()
		local watched = {}
		for _, event_type in ipairs(h.types) do watched[event_type] = true end
		helpers.assert_true(watched[TYPES.keyDown], "the CapsWord tap must see keystrokes")
	end)
end)




-- ===================================
-- ===================================
-- ======= 3/ Delimiters =============
-- ===================================
-- ===================================

helpers.describe("CapsWord watcher: a typed delimiter ends CapsWord only when checked", function()
	helpers.it("does not disable a reactivation during synchronous clear settlement (capsword-sync-reactivation)", function()
		local h = fresh_harness({ caps_word_idle_timeout_seconds = 1 })
		activate(h)
		local variables = package.loaded["keyboard.adapters.karabiner.ke_variables"]
		local supersede = variables.supersede_capsword_activation
		variables.supersede_capsword_activation = function(callback)
			local accepted, revision = supersede(callback)
			callback(true, nil, revision)
			activate(h)
			return accepted, revision
		end
		key(h, " ")
		helpers.assert_true(h.active, "the reentrant activation remains current")
		helpers.assert_eq(h.capslock, { false }, "only the clear settled before reactivation may affect the LED")
		local timers = timers_at(h, 1)
		helpers.assert_eq(#timers, 1, "the new activation must retain its inactivity timer")
	end)
	helpers.it("Space ends CapsWord at once, CapsLock off before the next letter", function()
		local h = fresh_harness()
		activate(h)
		key(h, "a")
		helpers.assert_eq(h.supersede_calls, 0, "a letter is no delimiter")
		key(h, " ")
		helpers.assert_eq(#h.writers, 1, "a checked Space ends CapsWord")
		helpers.assert_eq(h.capslock, { false }, "CapsLock goes off before the write settles")
		assert_logged(h, "delimiter typed")
	end)

	helpers.it("a second CapsWord action ends it at once and unlocks CapsLock", function()
		-- The Mac check « a second CapsWord gesture or shortcut switches CapsWord
		-- off and unlocks CapsLock » (TODO, To confirm on the Mac): gestures and
		-- keyboard shortcuts both run the catalogue action, which ends a running
		-- CapsWord through this one entry.
		local h = fresh_harness()
		helpers.assert_eq(h.watchers.deactivate_capsword_by_action(), true, "the watcher owns the CapsWord listener")
		helpers.assert_eq(h.capslock, {}, "nothing is unlocked while CapsWord is off")
		activate(h)
		key(h, "a")
		helpers.assert_eq(h.watchers.deactivate_capsword_by_action(), true)
		helpers.assert_eq(#h.writers, 1, "the action ends the running CapsWord")
		helpers.assert_eq(h.capslock, { false }, "CapsLock goes off at once, before the next letter")
		assert_logged(h, "switched off by its action")
	end)

	helpers.it("an unchecked Space leaves CapsWord on", function()
		local h = fresh_harness({ caps_word_terminators = { "tab", "enter" } })
		activate(h)
		key(h, " ")
		helpers.assert_eq(h.supersede_calls, 0, "Space was unchecked")
		key(h, "\r")
		helpers.assert_eq(#h.writers, 1, "a checked Enter still ends it")
	end)

	helpers.it("a no-break space ends CapsWord only through its own entry", function()
		local h = fresh_harness()
		activate(h)
		key(h, NBSP)
		helpers.assert_eq(h.supersede_calls, 0, "Space, Tab and Enter exclude the no-break space")
		local checked = fresh_harness({ caps_word_terminators = { "space", "nbsp" } })
		activate(checked)
		key(checked, NBSP)
		helpers.assert_eq(#checked.writers, 1, "a checked no-break space ends it")
	end)

	helpers.it("a keystroke without an active CapsWord costs no write", function()
		local h = fresh_harness()
		key(h, " ")
		helpers.assert_eq(h.supersede_calls, 0)
		helpers.assert_eq(h.capslock, {})
	end)
end)




-- ===================================
-- ===================================
-- ======= 4/ Inactivity =============
-- ===================================
-- ===================================

helpers.describe("CapsWord watcher: the inactivity delay", function()
	helpers.it("never arms a timer at 0 (never)", function()
		local h = fresh_harness()
		activate(h)
		helpers.assert_eq(#h.timers, 0)
	end)

	helpers.it("ends CapsWord when the delay passes after the activation", function()
		local h = fresh_harness({ caps_word_idle_timeout_seconds = 3 })
		activate(h)
		local timer = timers_at(h, 3)[1]
		helpers.assert_true(timer ~= nil, "the activation arms the delay")
		h.clock = h.clock + 3
		timer.callback()
		helpers.assert_eq(#h.writers, 1, "the delay ends CapsWord")
		helpers.assert_eq(h.capslock, { false })
		assert_logged(h, "no keystroke for 3 s")
	end)

	helpers.it("measures from the last keystroke", function()
		local h = fresh_harness({ caps_word_idle_timeout_seconds = 3 })
		activate(h)
		local first = timers_at(h, 3)[1]
		h.clock = h.clock + 2
		key(h, "a")
		h.clock = h.clock + 1
		first.callback()
		helpers.assert_eq(h.supersede_calls, 0, "a keystroke 1 s ago keeps CapsWord on")
		local rearmed = timers_at(h, 2)[1]
		helpers.assert_true(rearmed ~= nil, "the check waits the remaining 2 s")
		h.clock = h.clock + 2
		rearmed.callback()
		helpers.assert_eq(#h.writers, 1)
	end)

	helpers.it("a Karabiner exit and the watcher stop cancel the timer", function()
		local h = fresh_harness({ caps_word_idle_timeout_seconds = 5 })
		activate(h)
		local timer = timers_at(h, 5)[1]
		h.sentinels.claim_key(90, true, { ctrl = true, alt = true, cmd = true })
		helpers.assert_true(timer.cancelled, "a native exit leaves nothing to time out")
		activate(h)
		local second = timers_at(h, 5)[1]
		helpers.assert_true(h.watchers.stop_gesture_watcher(h.watcher))
		helpers.assert_true(second.cancelled, "the stopped lease owns no timer")
		second.callback()
		helpers.assert_eq(h.supersede_calls, 0, "a queued check of a stopped lease is inert")
	end)

	--- Applies a live delay change the way the menu does.
	local function select_delay(h, seconds)
		local state = {}
		for k, v in pairs(h.settings.DEFAULT_STATE) do state[k] = v end
		state.caps_word_idle_timeout_seconds = seconds
		state.caps_word_terminators = { "space", "tab", "enter" }
		helpers.assert_true(h.settings.apply_state(state))
	end

	helpers.it("a live 0 -> positive change arms the running session (CWM-001)", function()
		local h = fresh_harness()
		activate(h)
		helpers.assert_eq(#h.timers, 0)
		h.clock = h.clock + 1
		select_delay(h, 3)
		local timer = timers_at(h, 2)[1]
		helpers.assert_true(timer ~= nil, "the deadline is the new delay from the activation")
		h.clock = h.clock + 2
		timer.callback()
		helpers.assert_eq(#h.writers, 1, "the running session ends at the new deadline")
	end)

	helpers.it("a live shorter or longer change re-times the pending check (CWM-001)", function()
		local h = fresh_harness({ caps_word_idle_timeout_seconds = 10 })
		activate(h)
		local ten = timers_at(h, 10)[1]
		h.clock = h.clock + 1
		select_delay(h, 3)
		helpers.assert_true(ten.cancelled, "the old deadline is retired")
		local three = timers_at(h, 2)[1]
		helpers.assert_true(three ~= nil, "3 s counted from the activation leaves 2 s")
		select_delay(h, 8)
		helpers.assert_true(three.cancelled)
		helpers.assert_true(timers_at(h, 7)[1] ~= nil, "a longer delay waits longer")
		three.callback()
		helpers.assert_eq(h.supersede_calls, 0, "a retired check is inert")
	end)

	helpers.it("a live positive -> 0 change retires the check, a rollback restores it (CWM-001)", function()
		local h = fresh_harness({ caps_word_idle_timeout_seconds = 5 })
		activate(h)
		local timer = timers_at(h, 5)[1]
		select_delay(h, 0)
		helpers.assert_true(timer.cancelled)
		select_delay(h, 5)
		helpers.assert_eq(#timers_at(h, 5), 1, "restoring the delay (a refused save) re-arms one check")
	end)

	helpers.it("a delay change without an active CapsWord or after stop arms nothing (CWM-001)", function()
		local h = fresh_harness()
		select_delay(h, 3)
		helpers.assert_eq(#h.timers, 0)
		activate(h)
		helpers.assert_true(h.watchers.stop_gesture_watcher(h.watcher))
		local before = #h.timers
		select_delay(h, 4)
		helpers.assert_eq(#h.timers, before, "a stopped lease is not re-timed")
	end)

	helpers.it("a CapsWord the driver switched on itself starts the delay", function()
		local h = fresh_harness({ caps_word_idle_timeout_seconds = 1 })
		h.active = true
		helpers.assert_true(h.watchers.note_capsword_activated())
		helpers.assert_true(timers_at(h, 1)[1] ~= nil)
	end)
end)





-- ===================================
-- ===================================
-- ======= 5/ Shipped Defaults =======
-- ===================================
-- ===================================

helpers.describe("CapsWord watcher: the shipped defaults end CapsWord on typed punctuation", function()
	-- Karabiner no longer has the "." and "," exits (keys g and v): the typed
	-- characters end CapsWord here, whatever layout key, layer or dead key
	-- produced them, and a French spaced-punctuation carrier counts as typed.
	for _, text in ipairs({ ".", ",", ";", "\xE2\x80\xAF;", "\xC2\xA0", "\xE2\x80\xAF" }) do
		helpers.it(string.format("ends CapsWord on %q", text), function()
			local h = fresh_harness({ shipped = true })
			activate(h)
			key(h, text)
			helpers.assert_eq(#h.writers, 1, "a shipped delimiter ends CapsWord")
		end)
	end

	helpers.it("arms the shipped inactivity delay at the activation", function()
		local h = fresh_harness({ shipped = true })
		activate(h)
		local delay = require("keyboard.engine.caps_word_auto_off").idle_delay_ms(h.settings.policy()) / 1000
		helpers.assert_eq(delay, require("menu.engine.manifest_reader").default_for("shortcuts.caps_word.idle_timeout_seconds"),
			"the shipped delay is the manifest default")
		helpers.assert_eq(delay, 10, "10 s (maintainer decision of 2026-10-20)")
		helpers.assert_true(timers_at(h, delay)[1] ~= nil, "the delay counts from the activation")
	end)
end)





-- ======================================
-- ======================================
-- ======= 6/ Driver-Typed Output =======
-- ======================================
-- ======================================

helpers.describe("CapsWord watcher: text the driver types ends CapsWord on a delimiter", function()
	helpers.it("a hotstring or replayed delimiter in the driver's output ends CapsWord", function()
		local h = fresh_harness({ caps_word_terminators = { "period" } })
		local Output = require("keyboard.engine.capsword_output")
		activate(h)
		Output.report("BONJOUR")
		helpers.assert_eq(h.supersede_calls, 0, "output without a checked delimiter keeps CapsWord")
		Output.report("etc.")
		helpers.assert_eq(#h.writers, 1, "a checked delimiter in the output ends CapsWord")
		helpers.assert_eq(h.capslock, { false })
	end)

	helpers.it("the relay is inert without an active CapsWord and after the watcher stops", function()
		local h = fresh_harness()
		local Output = require("keyboard.engine.capsword_output")
		Output.report(" ")
		helpers.assert_eq(h.supersede_calls, 0, "no active CapsWord, no write")
		activate(h)
		helpers.assert_true(h.watchers.stop_gesture_watcher(h.watcher))
		Output.report(" ")
		helpers.assert_eq(h.supersede_calls, 0, "a stopped watcher receives nothing")
	end)
end)




-- ======================================
-- ======================================
-- ======= 7/ The Pause ==================
-- ======================================
-- ======================================

-- Windows and Linux end CapsWord when the driver pauses; macOS kept its
-- CapsLock on through the pause, the paused Karabiner graph holding no
-- CapsWord rule (paused-ends-capsword).
helpers.describe("CapsWord watcher: a pause ends CapsWord", function()
	helpers.it("(paused-ends-capsword) a pause ends a running CapsWord and its CapsLock", function()
		local h = fresh_harness()
		activate(h)
		helpers.assert_true(h.watchers.end_capsword_for_pause(), "the pause step settles")
		helpers.assert_eq(#h.writers, 1, "the Karabiner CapsWord is cleared")
		helpers.assert_eq(h.active, false)
		helpers.assert_eq(h.capslock[#h.capslock], false, "CapsLock is switched off")
		assert_logged(h, "script paused")
	end)

	helpers.it("(paused-ends-capsword) a pause keeps a CapsLock the user set themselves", function()
		local h = fresh_harness()
		helpers.assert_true(h.watchers.end_capsword_for_pause())
		helpers.assert_eq(h.supersede_calls, 0, "no CapsWord, no write")
		helpers.assert_eq(h.capslock, {}, "the user's CapsLock is untouched")
	end)
end)
