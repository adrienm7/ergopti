--- tests/unit/layouts/adapters/xkb_capture/test_xkb_native_events.lua

--- ==============================================================================
--- MODULE: Native XKB Event and Chord Tests
--- DESCRIPTION:
--- The production libxkbcommon backend under key events: text of any length, dead
--- keys, the Compose sequence a consumer withdraws, and the symbol each physical
--- shortcut chord produces.
---
--- FEATURES & RATIONALE:
--- 1. A key may type more bytes than the usual buffer holds: the whole text must
---    arrive, neither cut nor followed by foreign bytes.
--- 2. A dead key prints nothing until its sequence ends, and withdrawing a press
---    leaves the sequence the application really received.
--- 3. A chord is read with exactly its own modifiers, CapsLock off then on.
--- ==============================================================================

-- LuaJIT alone has ffi, which this file needs to reach libxkbcommon.
if not pcall(require, "ffi") then return true end

package.loaded["tests.support.layouts.adapters.xkb_native_fixture"] = nil
local Native = require("tests.support.layouts.adapters.xkb_native_fixture")
local helpers, CODE = Native.helpers, Native.CODE

--- Presses and releases one key, returning what the press returned.
local function tap(capture, code)
	local text, identity, err, control, mark = capture.process(code, 1)
	capture.process(code, 0)
	helpers.assert_nil(err)
	return text, identity, control, mark
end




-- =========================================
-- =========================================
-- ======= 1/ Text and dead keys ===========
-- =========================================
-- =========================================

local function key_text()
	-- 64 bytes is the size of the shared buffer, its terminator included.
	for _, case in ipairs({ { 1, 0, 3 }, { 21, 0, 63 }, { 20, 4, 64 }, { 21, 2, 65 }, { 60, 0, 180 } }) do
		helpers.it("returns all " .. case[3] .. " bytes a key types", function()
			Native.with_keymap(function(capture)
				local expected = ("€"):rep(case[1]) .. ("x"):rep(case[2])
				helpers.assert_eq(#expected, case[3])
				helpers.assert_eq(capture.peek_text(CODE.long), expected)
				helpers.assert_eq((tap(capture, CODE.long)), expected)
			end, { euros = case[1], letters = case[2] })
		end)
	end

	helpers.it("gives the library a buffer that holds the size it announces", function()
		Native.with_keymap(function(capture, state)
			local sizes = {}
			state.override.xkb_state_key_get_utf8 = function(real, xkb, keycode, buffer, size)
				sizes[#sizes + 1] = size
				helpers.assert_true(require("ffi").sizeof(buffer) >= size)
				return real.xkb_state_key_get_utf8(xkb, keycode, buffer, size)
			end
			helpers.assert_eq(#capture.peek_text(CODE.long), 180)
			helpers.assert_eq(sizes, { 64, 181 })
		end, { euros = 60, letters = 0 })
	end)

	helpers.it("returns no text when the library refuses to write it", function()
		Native.with_keymap(function(capture, state)
			for _, answers in ipairs({ { -1 }, { 0 }, { 70, 0 }, { 70, -1 } }) do
				local calls = 0
				state.override.xkb_state_key_get_utf8 = function()
					calls = calls + 1
					return answers[calls]
				end
				helpers.assert_eq(capture.peek_text(CODE.a), "")
				helpers.assert_eq(calls, #answers)
				calls = 0
				helpers.assert_nil((capture.process(CODE.a, 1)))
			end
		end)
	end)

	helpers.it("names the key by its symbol where Ctrl changes its text", function()
		Native.with_keymap(function(capture)
			capture.process(CODE.ctrl, 1)
			local text, identity = capture.process(CODE.a, 1)
			helpers.assert_eq(text, "\1")
			helpers.assert_eq(identity, "a")
		end)
	end)
end

helpers.describe("xkb_capture native: text and dead keys", key_text)

local function dead_keys()
	helpers.it("composes a dead key with the next letter, Shift included", function()
		Native.with_keymap(function(capture)
			local text, identity = tap(capture, CODE.dead)
			helpers.assert_nil(text)
			helpers.assert_nil(identity)
			capture.process(CODE.shift, 1)
			helpers.assert_eq((tap(capture, CODE.e)), "É", "the Shift press does not end the sequence")
			capture.process(CODE.shift, 0)
			helpers.assert_eq((tap(capture, CODE.e)), "e", "the sequence is over")
		end)
	end)

	helpers.it("types nothing for a letter inside a longer sequence", function()
		Native.with_keymap(function(capture)
			tap(capture, CODE.latch)
			helpers.assert_nil((tap(capture, CODE.a)), "a may still become æ")
			helpers.assert_eq((tap(capture, CODE.e)), "æ")
		end, { extra = " replace key <FK02> {[Multi_key]};" })
	end)

	helpers.it("types the letter that cannot complete a sequence", function()
		Native.with_keymap(function(capture)
			tap(capture, CODE.dead)
			helpers.assert_eq((tap(capture, CODE.x)), "x")
			helpers.assert_eq((tap(capture, CODE.e)), "e", "the canceled sequence is forgotten")
		end)
	end)

	helpers.it("refuses a Compose status the library does not define", function()
		Native.with_keymap(function(capture, state)
			state.override.xkb_compose_state_get_status = function() return 4 end
			local text, identity, err = capture.process(CODE.a, 1)
			helpers.assert_nil(text)
			helpers.assert_nil(identity)
			helpers.assert_contains(err, "invalid Compose status: invalid")
		end)
	end)

	helpers.it("answers for a key the keymap leaves empty", function()
		Native.with_keymap(function(capture)
			local text, identity, control = tap(capture, 0)
			helpers.assert_nil(text)
			helpers.assert_nil(identity)
			helpers.assert_nil(control)
		end)
	end)
end

helpers.describe("xkb_capture native: dead keys", dead_keys)

helpers.describe("xkb_capture native: a key without a symbol", function()
	-- A user's Compose file may start a sequence on any keysym, but not on none.
	helpers.it("gives Compose no keysym", function()
		Native.with_keymap(function(capture, state)
			local fed = {}
			state.override.xkb_compose_state_feed = function(real, compose, sym)
				fed[#fed + 1] = tonumber(sym)
				return real.xkb_compose_state_feed(compose, sym)
			end
			tap(capture, CODE.beyond - 1)
			tap(capture, CODE.a)
			helpers.assert_eq(fed, { 0, 0x61 })
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Withdrawing a press ==========
-- =========================================
-- =========================================

local function withdrawn_presses()
	helpers.it("composes again with the letter that follows a withdrawn one", function()
		Native.with_keymap(function(capture)
			tap(capture, CODE.dead)
			local text, _, _, mark = tap(capture, CODE.e)
			helpers.assert_eq(text, "é")
			helpers.assert_eq(capture.restore_compose(mark), true)
			helpers.assert_eq((tap(capture, CODE.a)), "á", "the application still holds the dead key")
		end)
	end)

	helpers.it("forgets a dead key the application never received", function()
		Native.with_keymap(function(capture)
			local _, _, _, mark = tap(capture, CODE.dead)
			helpers.assert_eq(capture.restore_compose(mark), true)
			helpers.assert_eq((tap(capture, CODE.e)), "e")
		end)
	end)

	helpers.it("ignores a Shift press inside the sequence it restores", function()
		Native.with_keymap(function(capture)
			tap(capture, CODE.dead)
			tap(capture, CODE.shift)
			local _, _, _, mark = tap(capture, CODE.x)
			helpers.assert_eq(capture.restore_compose(mark), true)
			helpers.assert_eq((tap(capture, CODE.e)), "é")
		end)
	end)

	helpers.it("starts the new keymap without the sequence of the old one", function()
		Native.with_keymap(function(capture)
			tap(capture, CODE.dead)
			local _, _, _, mark = tap(capture, CODE.e)
			helpers.assert_eq(capture.reset_state(), true)
			helpers.assert_eq(capture.restore_compose(mark), true)
			helpers.assert_eq((tap(capture, CODE.e)), "e")
		end)
	end)
end

helpers.describe("xkb_capture native: withdrawing a press", withdrawn_presses)




-- =========================================
-- =========================================
-- ======= 3/ Physical chords ==============
-- =========================================
-- =========================================

-- The key CODE.control types another character under each modifier.
local CHORDS = {
	{ {}, "c", "C" },
	{ { shift = true }, "C", "C" },
	{ { ctrl = true }, "ç", "Ç" },
	{ { alt = true }, "ć", "Ć" },
	{ { super = true }, "č", "Č" },
	{ { ctrl = true, alt = true, shift = false }, "¢", "¢" },
}

local function chord_rows()
	helpers.it("reads each chord with its own modifiers, CapsLock off then on", function()
		Native.with_keymap(function(capture)
			capture.process(CODE.shift, 1)
			tap(capture, CODE.caps)
			for _, chord in ipairs(CHORDS) do
				local rows = capture._capture_chord_sources_for_test({ { code = CODE.control, mods = chord[1] } })
				helpers.assert_eq(#rows, 2)
				helpers.assert_eq(rows[1].identity, chord[2])
				helpers.assert_eq(rows[2].identity, chord[3])
				helpers.assert_eq({ rows[1].caps, rows[2].caps }, { false, true })
				helpers.assert_eq(rows[1].mods, chord[1])
				helpers.assert_eq(rows[2].code, CODE.control)
			end
		end)
	end)

	helpers.it("names a dead key by its symbol and an empty key by nothing", function()
		Native.with_keymap(function(capture)
			local rows = capture._capture_chord_sources_for_test({ { code = CODE.dead, mods = {} },
				{ code = CODE.a, mods = {} }, { code = 85, mods = {} } })
			helpers.assert_eq(#rows, 6)
			helpers.assert_eq(rows[1], { code = CODE.dead, mods = {}, caps = false, dead = true, keysym = 0xfe51 })
			helpers.assert_eq(rows[3], { code = CODE.a, mods = {}, caps = false, dead = false,
				keysym = 0x61, identity = "a" })
			helpers.assert_eq(rows[5], { code = 85, mods = {}, caps = false, dead = false })
		end)
	end)

	helpers.it("does not take a dead key's name for the next key", function()
		Native.with_keymap(function(capture, state)
			for _, length in ipairs({ -1, 0 }) do
				state.override.xkb_keysym_get_name = function(real, symbol, buffer, size)
					if symbol == 0x61 then return length end
					return real.xkb_keysym_get_name(symbol, buffer, size)
				end
				local rows = capture._capture_chord_sources_for_test({ { code = CODE.dead, mods = {} },
					{ code = CODE.a, mods = {} } })
				helpers.assert_eq({ rows[2].dead, rows[3].dead }, { true, false })
			end
		end)
	end)

	helpers.it("reads the locks the desktop acknowledges, not the reconstructed ones", function()
		local request = { { code = 5, mods = {} } }
		local NUM_LOCK, CAPS_AND_NUM_LOCK = 16, 18
		Native.with_keymap(function(capture, state)
			local rows = capture._capture_chord_sources_for_test(request)
			helpers.assert_eq(rows[1].identity, "4")
			for _, locked in ipairs({ NUM_LOCK, CAPS_AND_NUM_LOCK }) do
				state.input.locked_mods, state.input.mods = locked, locked
				local view = assert(capture.chord_source_view(assert(capture.chord_sources(request))))
				helpers.assert_eq({ view.chords[1].identity, view.chords[2].identity }, { "$", "$" })
			end
			tap(capture, CODE.num)
			helpers.assert_eq(capture._capture_chord_sources_for_test(request)[1].identity, "$",
				"without an acknowledgment the live lock is read")
			helpers.assert_contains(state.input_reads[1].identity, "xkb_symbols")
			helpers.assert_eq(state.input_reads[1].groups, 2)
		end)
	end)

	helpers.it("reads the active group", function()
		Native.with_keymap(function(capture)
			helpers.assert_eq(capture.select_group(1), true)
			local rows = capture._capture_chord_sources_for_test({ { code = CODE.a, mods = {} } })
			helpers.assert_eq({ rows[1].identity, rows[2].identity }, { "q", "Q" })
		end)
	end)
end

helpers.describe("xkb_capture native: physical chords", chord_rows)

--- Makes the library answer `index` for the modifier called `name`.
local function move_modifier(state, name, index)
	state.override.xkb_keymap_mod_get_index = function(real, keymap, asked)
		return asked == name and index or real.xkb_keymap_mod_get_index(keymap, asked)
	end
end

local function chord_refusals()
	helpers.it("refuses a chord whose modifier the keymap lacks, and only that one", function()
		Native.with_keymap(function(capture, state)
			for _, index in ipairs({ 32, 0xffffffff }) do
				move_modifier(state, "Super", index)
				local rows, reason = capture._capture_chord_sources_for_test({ { code = CODE.a, mods = { super = true } } })
				helpers.assert_nil(rows)
				helpers.assert_contains(reason, "physical modifier unavailable in this XKB keymap")
				rows = capture._capture_chord_sources_for_test({ { code = CODE.a, mods = { super = false, ctrl = true } } })
				helpers.assert_eq(rows[1].identity, "a")
			end
		end)
	end)

	helpers.it("refuses a keymap without a CapsLock modifier", function()
		Native.with_keymap(function(capture, state)
			for _, index in ipairs({ 32, 0xffffffff }) do
				move_modifier(state, "Lock", index)
				local rows, reason = capture._capture_chord_sources_for_test({ { code = CODE.a, mods = {} } })
				helpers.assert_nil(rows)
				helpers.assert_eq(reason, "physical-lock-modifier-unavailable")
			end
		end)
	end)

	helpers.it("releases its state when the library refuses midway", function()
		Native.with_keymap(function(capture, state)
			local request = { { code = CODE.a, mods = {} } }
			state.override.xkb_state_key_get_one_sym = function() error("symbol lookup refused", 0) end
			local rows, reason = capture._capture_chord_sources_for_test(request)
			helpers.assert_nil(rows)
			helpers.assert_eq(reason, "symbol lookup refused")
			helpers.assert_eq(state.live.xkb_state_new, 1, "only the live state is left")
			state.override = { xkb_state_new = function() return nil end }
			rows, reason = capture._capture_chord_sources_for_test(request)
			helpers.assert_nil(rows)
			helpers.assert_contains(reason, "xkb_state_new failed for physical chord")
		end)
	end)

	helpers.it("reports input modifiers the desktop cannot read", function()
		Native.with_keymap(function(capture, state)
			state.probe.read_input_state = nil
			local receipt, reason = capture.chord_sources({ { code = CODE.a, mods = {} } })
			helpers.assert_nil(receipt)
			helpers.assert_eq(reason, "physical-input-modifiers-unavailable")
		end)
	end)
end

helpers.describe("xkb_capture native: refused chords", chord_refusals)
