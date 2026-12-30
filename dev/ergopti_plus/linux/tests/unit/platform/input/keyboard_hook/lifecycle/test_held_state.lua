--- tests/unit/platform/input/keyboard_hook/lifecycle/test_held_state.lua

--- ==============================================================================
--- MODULE: What The Hook Says Is Held
--- DESCRIPTION:
--- An injection releases the modifiers the application saw and presses them
--- back, a chord asks which Shift is down, an expansion must know which keys it
--- would press twice. Each answer is read here from keys typed on one or two
--- keyboards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT = "/dev/input/event1", "/dev/input/event2"
local LEFT_SHIFT, RIGHT_SHIFT, ALTGR, CTRL, ALT, META = 42, 54, 100, 29, 56, 125
local MENU = 127

--- Runs a body with `codes` held, in order; { path, code } names the keyboard.
--- @param codes table
--- @param body function Receives the world.
local function holding(codes, body)
	Session.run({ keyboards = { LEFT, RIGHT } }, function(w)
		-- XKB options can put Shift on any key.
		w.on.modifier_role = function(usual, code) return code == MENU and "shift" or usual(code) end
		for _, held in ipairs(codes) do
			local path, code = LEFT, held
			if type(held) == "table" then path, code = held[1], held[2] end
			w.type(path, { code, 1 })
		end
		body(w)
	end)
end





-- =====================================
-- =====================================
-- ======= 1/ Modifier key codes =======
-- =====================================
-- =====================================

helpers.describe("keyboard hook: the modifier keys that are down", function()

	helpers.it("lists the text modifiers in press order, each key once", function()
		for _, case in ipairs({
			{ {}, {}, "nothing held" },
			{ { RIGHT_SHIFT, ALTGR, LEFT_SHIFT }, { RIGHT_SHIFT, ALTGR, LEFT_SHIFT }, "press order, both Shifts told apart" },
			{ { CTRL, LEFT_SHIFT, ALT, META }, { LEFT_SHIFT }, "a shortcut modifier selects no level" },
			{ { LEFT_SHIFT, { RIGHT, LEFT_SHIFT } }, { LEFT_SHIFT }, "one key of two keyboards is one code" },
		}) do
			holding(case[1], function(w) helpers.assert_eq(w.hook.held_text_modifier_codes(), case[2], case[3]) end)
		end
	end)

	helpers.it("lists the shortcut modifiers in press order, each key once", function()
		for _, case in ipairs({
			{ {}, {}, "nothing held" },
			{ { META, CTRL, ALT }, { META, CTRL, ALT }, "press order" },
			{ { LEFT_SHIFT, ALT, ALTGR }, { ALT }, "a level modifier starts no shortcut" },
			{ { CTRL, { RIGHT, CTRL } }, { CTRL }, "one key of two keyboards is one code" },
		}) do
			holding(case[1], function(w) helpers.assert_eq(w.hook.held_shortcut_modifier_codes(), case[2], case[3]) end)
		end
	end)

	helpers.it("names the side of the one Shift held", function()
		for _, case in ipairs({
			{ {}, nil, "no Shift" },
			{ { LEFT_SHIFT }, "left", "the left one" },
			{ { RIGHT_SHIFT }, "right", "the right one" },
			{ { LEFT_SHIFT, { RIGHT, LEFT_SHIFT } }, "left", "the left one of two keyboards" },
			{ { LEFT_SHIFT, RIGHT_SHIFT }, nil, "both name no side" },
			{ { MENU }, nil, "a key remapped to Shift has no side" },
			{ { LEFT_SHIFT, MENU }, nil, "nor has it beside a real one" },
			{ { CTRL }, nil, "Ctrl is no Shift" },
		}) do
			holding(case[1], function(w) helpers.assert_eq(w.hook.held_shift_side(), case[2], case[3]) end)
		end
	end)

	helpers.it("names each held role and no other", function()
		for _, case in ipairs({
			{ {}, {}, "nothing held" },
			{ { LEFT_SHIFT }, { shift = true }, "Shift" },
			{ { CTRL }, { ctrl = true }, "Ctrl" },
			{ { ALT }, { alt = true }, "Alt" },
			{ { ALTGR }, { altgr = true }, "AltGr" },
			{ { META }, { meta = true }, "Super" },
		}) do
			holding(case[1], function(w) helpers.assert_eq(w.hook.held_modifiers(), case[2], case[3]) end)
		end
	end)

end)

helpers.describe("keyboard hook: the forwarded keys that are down", function()

	helpers.it("lists the plain keys the desktop still sees pressed, sorted and once each", function()
		holding({ 48, 30, 46, { RIGHT, 30 }, LEFT_SHIFT, 20, 17, { RIGHT, 44 } }, function(w)
			helpers.assert_eq(w.hook.held_forwarded_keys(), { 17, 20, 30, 44, 46, 48 },
				"an injection must know every key a new press of which the kernel drops")
			w.type(LEFT, { 30, 0 }, { 46, 0 })
			helpers.assert_eq(w.hook.held_forwarded_keys(), { 17, 20, 30, 44, 48 },
				"a key the other keyboard still holds stays down, a released one leaves")
		end)
	end)

	helpers.it("lists nothing when the keyboard is only observed", function()
		Session.run({ observe = true }, function(w)
			w.type(LEFT, { 30, 1 })
			helpers.assert_eq(w.hook.held_forwarded_keys(), {}, "nothing was forwarded")
		end)
	end)

end)





-- =====================================
-- =====================================
-- ======= 2/ The CapsLock light =======
-- =====================================
-- =====================================

helpers.describe("keyboard hook: whether CapsLock is locked", function()

	helpers.it("reads the CapsLock light of the first open keyboard", function()
		Session.run({ keyboards = { LEFT, RIGHT } }, function(w)
			for _, case in ipairs({
				{ {}, false, "no light" },
				{ { [1] = true }, true, "the CapsLock light" },
				{ { [0] = true }, false, "NumLock is another light" },
			}) do
				w.leds[LEFT] = case[1]
				w.leds[RIGHT] = { [1] = not case[2] or nil }
				helpers.assert_eq(w.hook.caps_lock_on(), case[2], case[3])
			end
			w.reader.close("keyboard:" .. LEFT)
			w.leds[RIGHT] = { [1] = true }
			helpers.assert_eq(w.hook.caps_lock_on(), true, "a closed keyboard is passed over")
		end)
	end)

	helpers.it("is read again from the keyboard that lost events, not from the first one", function()
		Session.run({ keyboards = { LEFT, RIGHT } }, function(w)
			w.leds[RIGHT] = { [1] = true }
			w.kernel["keyboard:" .. RIGHT].synchronized = false
			w.queues[RIGHT] = { { type = 0, code = 3, value = 0, timestamp_us = 1 }, { type = 0, code = 0, value = 0, timestamp_us = 2 } }
			w.hook.pump()
			helpers.assert_eq({ w.hook.isRunning(), w.capture.caps_locked() }, { true, true })
		end)
	end)

	helpers.it("answers nil and why when the state is unknown", function()
		Session.run({}, function(w)
			w.on.active_leds = function() return nil, "the light query failed" end
			local locked, reason = w.hook.caps_lock_on()
			helpers.assert_eq(locked, nil, "an unread light is not an unlocked one")
			helpers.assert_eq(reason, "the light query failed")
			w.hook.stop()
			locked, reason = w.hook.caps_lock_on()
			helpers.assert_eq(locked, nil, "no keyboard answers after stop")
			helpers.assert_type(reason, "string")
		end)
	end)

end)





-- ====================================
-- ====================================
-- ======= 3/ The CapsWord lock =======
-- ====================================
-- ====================================

--- An emitter counting its calls and answering `answers` in turn, then true.
--- @param answers table|nil Each { emitted, outcome }.
--- @return function emit, table calls
local function counting_emitter(answers)
	local calls = { count = 0 }
	return function()
		calls.count = calls.count + 1
		local answer = answers and answers[calls.count]
		if answer then return answer[1], answer[2] end
		return true
	end, calls
end

helpers.describe("keyboard hook: a CapsWord session takes the CapsLock", function()

	helpers.it("needs both an emitter and a loss callback", function()
		Session.run({}, function(w)
			local noop = function() return true end
			for _, arguments in ipairs({ { nil, noop }, { noop, nil }, { true, noop }, { noop, "lost" } }) do
				local failure = tostring(helpers.assert_throws(function() w.hook.lock_caps_for_word(arguments[1], arguments[2]) end))
				helpers.assert_contains(failure, "test_held_state.lua", "the fault is the caller's")
				helpers.assert_contains(failure, "needs an emitter and a loss callback")
			end
			helpers.assert_eq(w.hook.caps_word_lock_held(), false, "a refused call holds nothing")
		end)
	end)

	helpers.it("refuses a second session and a stopped hook, saying why", function()
		Session.run({}, function(w)
			local emit, calls = counting_emitter()
			helpers.assert_eq(w.hook.lock_caps_for_word(emit, emit), true)
			local locked, reason = w.hook.lock_caps_for_word(emit, emit)
			helpers.assert_eq({ locked, type(reason) }, { false, "string" }, "one session at a time")
			helpers.assert_eq(calls.count, 1, "the second one sent no CapsLock")
			w.hook.stop()
			locked, reason = w.hook.lock_caps_for_word(emit, emit)
			helpers.assert_eq({ locked, type(reason) }, { false, "string" }, "nothing to lock without capture")
			helpers.assert_eq(w.hook.caps_word_lock_held(), false)
		end)
	end)

	helpers.it("rides a CapsLock the user locked, without a key", function()
		Session.run({}, function(w)
			w.type(LEFT, { 58, 1 }, { 58, 0 })
			local emit, calls = counting_emitter()
			helpers.assert_eq(w.hook.lock_caps_for_word(emit, emit), true)
			helpers.assert_eq(w.hook.caps_word_lock_held(), true)
			helpers.assert_eq(w.hook.release_caps_word_lock(), true)
			helpers.assert_eq(calls.count, 0, "the user's own lock is neither taken nor given back")
			helpers.assert_eq(w.capture.caps_locked(), true)
		end)
	end)

	helpers.it("cannot be released while its own key is being sent", function()
		Session.run({}, function(w)
			local during
			local locked = w.hook.lock_caps_for_word(function()
				during = during == nil and w.hook.release_caps_word_lock()
				return true
			end, function() end)
			helpers.assert_eq({ locked, during }, { true, false }, "the unlock waits for the lock")
			helpers.assert_eq(w.hook.release_caps_word_lock(), true, "and works once it is acknowledged")
			helpers.assert_eq(w.hook.caps_word_lock_held(), false)
		end)
	end)

	helpers.it("keeps the debt of a key that may have been sent, not of one that was not", function()
		for _, case in ipairs({
			{ { false, { kind = "refused" } }, false, true, "a key refused before output leaves nothing locked" },
			{ { false, nil }, true, false, "an unacknowledged key may have locked the desktop" },
		}) do
			Session.run({}, function(w)
				local emit, calls = counting_emitter({ case[1] })
				local locked, reason = w.hook.lock_caps_for_word(emit, function() end)
				helpers.assert_eq({ locked, type(reason) }, { false, "string" })
				helpers.assert_eq(w.hook.caps_word_lock_held(), case[2], case[4])
				helpers.assert_eq(w.hook.release_caps_word_lock(), case[3], case[4])
				helpers.assert_eq(calls.count, 1, "an unknown lock is never toggled again")
			end)
		end
	end)

	helpers.it("never toggles an unknown lock, even once a light says CapsLock is on", function()
		Session.run({}, function(w)
			local emit, calls = counting_emitter({ { false, nil } })
			w.hook.lock_caps_for_word(emit, function() end)
			w.leds[LEFT], w.keyboards = { [1] = true }, { LEFT, RIGHT }
			helpers.assert_eq({ w.check(), w.capture.caps_locked() }, { true, true })
			helpers.assert_eq({ w.hook.release_caps_word_lock(), calls.count }, { false, 1 })
		end)
	end)

end)
