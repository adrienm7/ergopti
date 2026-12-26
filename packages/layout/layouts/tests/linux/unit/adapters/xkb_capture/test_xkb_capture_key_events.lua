--- tests/unit/layouts/adapters/xkb_capture/test_xkb_capture_key_events.lua

--- ==============================================================================
--- MODULE: XKB Capture Key Event Tests
--- DESCRIPTION:
--- What the keyboard hook may ask about one key: its text, its modifier role, the
--- answer of its press, and the Compose sequence that press belongs to.
---
--- FEATURES & RATIONALE:
--- 1. A refusal always sits in the error slot with a reason, never in the text.
--- 2. A press withdrawn from Compose restores the exact earlier sequence, or an
---    empty one with the reason when the library disagrees.
--- ==============================================================================

package.loaded["tests.support.layouts.adapters.xkb_session_fixture"] = nil
local Session = require("tests.support.layouts.adapters.xkb_session_fixture")
local helpers = Session.helpers

local NOT_READY = "XKB capture state is not ready"
local BAD_CODE = "evdev keycode must be a non-negative integer"
local BAD_VALUE = "evdev value must be 0, 1 or 2"





-- =========================================
-- =========================================
-- ======= 1/ Questions about a key ========
-- =========================================
-- =========================================

-- Every keysym that makes a key a modifier, from keysymdef.h.
local ROLES = {
	{ 0xffe1, "shift" }, { 0xffe2, "shift" }, { 0xffe3, "ctrl" }, { 0xffe4, "ctrl" },
	{ 0xffe7, "alt" }, { 0xffe8, "alt" }, { 0xffe9, "alt" }, { 0xffea, "alt" },
	{ 0xffeb, "meta" }, { 0xffec, "meta" }, { 0xffed, "meta" }, { 0xffee, "meta" },
	{ 0xfe03, "altgr" }, { 0xfe11, "altgr" }, { 0xff7e, "altgr" },
	{ 0xffe5 }, { 0xffe6 }, { 0x61 }, { 0xff0d },
}

-- The two questions share their refusals.
local QUESTIONS = { { "peek_text", "key_utf8" }, { "modifier_role", "key_sym" } }

local function questions()
	for _, question in ipairs(QUESTIONS) do
		local ask, native = question[1], question[2]
		helpers.it(ask .. " refuses what it cannot answer", function()
			Session.with_backend(function(capture, state)
				local value, reason = capture[ask](30)
				helpers.assert_nil(value)
				helpers.assert_eq(reason, NOT_READY)
				capture.load("keymap", "C")
				state.calls = {}
				for _, code in ipairs({ -1, 1.5, "30", false }) do
					value, reason = capture[ask](code)
					helpers.assert_nil(value)
					helpers.assert_eq(reason, BAD_CODE)
				end
				helpers.assert_eq(state.calls, {})
				state.answer[native] = Session.raise("lookup failed")
				value, reason = capture[ask](30)
				helpers.assert_nil(value)
				helpers.assert_eq(reason, "lookup failed")
			end)
		end)

		helpers.it(ask .. " asks for the XKB code of the key, from evdev 0", function()
			Session.with_session(function(capture, state)
				local _, first = capture[ask](0)
				local _, second = capture[ask](31)
				helpers.assert_nil(first)
				helpers.assert_nil(second)
				helpers.assert_eq(state.calls, { { native, 8 }, { native, 39 } })
				helpers.assert_eq(capture.EVDEV_TO_XKB_OFFSET, 8, "the offset other readers use")
			end)
		end)
	end

	helpers.it("gives each modifier keysym its role and no other key one", function()
		Session.with_session(function(capture, state)
			for _, case in ipairs(ROLES) do
				state.symbol = case[1]
				helpers.assert_eq(capture.modifier_role(30), case[2], string.format("0x%x", case[1]))
			end
		end)
	end)
end

helpers.describe("xkb_capture events: questions about a key", questions)





-- =========================================
-- =========================================
-- ======= 2/ Key transitions ==============
-- =========================================
-- =========================================

--- Asserts that an event is refused with `reason` in the error slot alone.
local function assert_refused(capture, code, value, reason)
	local text, identity, err, control, mark = capture.process(code, value)
	helpers.assert_nil(text)
	helpers.assert_nil(identity)
	helpers.assert_eq(err, reason)
	helpers.assert_nil(control)
	helpers.assert_nil(mark)
end

local function transitions()
	helpers.it("refuses a malformed event without touching the state", function()
		Session.with_backend(function(capture, state)
			assert_refused(capture, 30, 1, NOT_READY)
			capture.load("keymap", "C")
			state.calls = {}
			for _, case in ipairs({ { -1, 1, BAD_CODE }, { 1.5, 1, BAD_CODE }, { "30", 1, BAD_CODE },
				{ 30, 3, BAD_VALUE }, { 30, -1, BAD_VALUE }, { 30, "1", BAD_VALUE } }) do
				assert_refused(capture, case[1], case[2], case[3])
			end
			helpers.assert_eq(state.calls, {})
		end)
	end)

	helpers.it("commits evdev 0 like any other key", function()
		Session.with_session(function(capture, state)
			helpers.assert_eq((capture.process(0, 1)), "text")
			helpers.assert_nil((capture.process(0, 0)))
			local updates = {}
			for _, call in ipairs(state.calls) do if call[1] == "update_key" then updates[#updates + 1] = call end end
			helpers.assert_eq(updates, { { "update_key", 8, 1 }, { "update_key", 8, 0 } })
		end)
	end)

	helpers.it("reports the Home key of a keypad that types an empty text", function()
		Session.with_session(function(capture, state)
			state.symbol = 0xff95
			state.answer.key_utf8 = function() return "" end
			local text, _, err, control = capture.process(71, 1)
			helpers.assert_eq(text, "")
			helpers.assert_nil(err)
			helpers.assert_eq(control, "home")
		end)
	end)

	helpers.it("puts a native failure in the error slot alone", function()
		for _, case in ipairs({ { "key_sym", 1 }, { "update_key", 1 }, { "update_key", 0 } }) do
			Session.with_session(function(capture, state)
				state.answer[case[1]] = Session.raise("native failure")
				assert_refused(capture, 30, case[2], "native failure")
			end)
		end
	end)

	helpers.it("notices a layout change made by a key, even one undone at once", function()
		for _, value in ipairs({ 0, 1 }) do
			Session.with_session(function(capture, state)
				local _, _, receipt = capture.inverse_table()
				helpers.assert_eq(capture.inverse_current(receipt), true)
				for _, group in ipairs({ 1, 0 }) do
					state.capture_group = group
					capture.process(99, value)
				end
				helpers.assert_eq(capture.inverse_current(receipt), false)
			end)
		end
	end)
end

helpers.describe("xkb_capture events: transitions", transitions)





-- =========================================
-- =========================================
-- ======= 3/ The Compose sequence =========
-- =========================================
-- =========================================

--- Presses one key whose symbol and Compose status are given; returns its mark.
local function press(capture, state, symbol, status)
	state.symbol, state.status = symbol, status
	local _, _, err, _, mark = capture.process(30, 1)
	helpers.assert_nil(err)
	return mark
end

local DEAD_ACUTE, DEAD_GRAVE = 0xfe51, 0xfe50

local function sequences()
	helpers.it("marks each press with the sequence before it", function()
		Session.with_session(function(capture, state)
			helpers.assert_eq(press(capture, state, DEAD_ACUTE, "composing").pending, {})
			helpers.assert_eq(press(capture, state, DEAD_GRAVE, "composing").pending, { DEAD_ACUTE })
			state.answer.compose_feed = function() return false end
			helpers.assert_eq(press(capture, state, 0xffe1, "composing").pending, { DEAD_ACUTE, DEAD_GRAVE })
			state.answer.compose_feed = nil
			helpers.assert_eq(press(capture, state, nil, "composing").pending, { DEAD_ACUTE, DEAD_GRAVE },
				"an ignored symbol joins no sequence")
			helpers.assert_eq(press(capture, state, 0x61, "composed").pending, { DEAD_ACUTE, DEAD_GRAVE, 0 })
			helpers.assert_eq(press(capture, state, 0x61, "nothing").pending, {}, "a completed sequence is over")
		end)
	end)

	helpers.it("feeds the earlier sequence again, from a clean Compose state", function()
		Session.with_session(function(capture, state)
			press(capture, state, DEAD_ACUTE, "composing")
			press(capture, state, DEAD_GRAVE, "composing")
			local mark = press(capture, state, 0x61, "composed")
			state.calls, state.status = {}, "composing"
			local ok, reason = capture.restore_compose(mark)
			helpers.assert_eq(ok, true)
			helpers.assert_nil(reason)
			helpers.assert_eq(state.calls, { { "compose_reset" }, { "compose_feed", DEAD_ACUTE }, { "compose_status" },
				{ "compose_feed", DEAD_GRAVE }, { "compose_status" } })
			helpers.assert_eq(press(capture, state, 0x61, "composed").pending, { DEAD_ACUTE, DEAD_GRAVE })
		end)
	end)

	helpers.it("empties the sequence when the library disagrees", function()
		Session.with_session(function(capture, state)
			press(capture, state, DEAD_ACUTE, "composing")
			local mark = press(capture, state, 0x61, "composed")
			state.calls, state.status = {}, "cancelled"
			local ok, reason = capture.restore_compose(mark)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(reason, ("the restored Compose sequence reads %s, not composing"):format("cancelled"))
			helpers.assert_eq(state.calls[#state.calls], { "compose_reset" })
			helpers.assert_eq(Session.count(state, "compose_reset"), 2)
			helpers.assert_eq(press(capture, state, 0x61, "nothing").pending, {})
		end)
	end)

	helpers.it("only resets for a mark of a replaced session", function()
		Session.with_session(function(capture, state)
			press(capture, state, DEAD_ACUTE, "composing")
			local mark = press(capture, state, 0x61, "composed")
			capture.reset_state()
			state.calls = {}
			helpers.assert_eq(capture.restore_compose(mark), true)
			helpers.assert_eq(state.calls, { { "compose_reset" } })
		end)
	end)

	helpers.it("refuses without a session or a mark", function()
		Session.with_backend(function(capture, state)
			local ok, reason = capture.restore_compose({ pending = {} })
			helpers.assert_eq({ ok, reason }, { false, NOT_READY })
			capture.load("keymap", "C")
			state.calls = {}
			for _, mark in ipairs({ false, "mark", {}, { pending = "sequence" } }) do
				ok, reason = capture.restore_compose(mark)
				helpers.assert_eq({ ok, reason }, { false, "a Compose mark from XkbCapture.process is required" })
			end
			helpers.assert_eq(state.calls, {})
		end)
	end)
end

helpers.describe("xkb_capture events: the Compose sequence", sequences)
