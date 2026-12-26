--- tests/unit/layouts/adapters/xkb_capture/test_xkb_native_translations.lua

--- ==============================================================================
--- MODULE: Native XKB Translation Tests
--- DESCRIPTION:
--- What the production libxkbcommon backend answers for a keymap whose every key is
--- known: the injection table, the plain sources, the number row and the physical
--- chords.
---
--- FEATURES & RATIONALE:
--- 1. Every answer is what an application would receive from that exact chord, not
---    what the name of a level suggests.
--- 2. The questions are asked on detached states: the keys the user holds and the
---    locks change nothing except where the answer says so.
--- 3. A native refusal in the middle of an enumeration releases the state it used.
--- ==============================================================================

-- LuaJIT alone has ffi, which this file needs to reach libxkbcommon.
if not pcall(require, "ffi") then return true end

package.loaded["tests.support.layouts.adapters.xkb_native_fixture"] = nil
local Native = require("tests.support.layouts.adapters.xkb_native_fixture")
local helpers, CODE = Native.helpers, Native.CODE

local NUMBER_ROW = { 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 }

--- Presses and releases one key.
local function tap(capture, code)
	capture.process(code, 1)
	capture.process(code, 0)
end

--- Holds Shift and locks CapsLock, the state a detached question must ignore.
local function hold_and_lock(capture)
	capture.process(CODE.shift, 1)
	tap(capture, CODE.caps)
end

--- Makes the `nth` creation of a state from now on refuse, or raise with `failure`.
local function refuse_state(state, nth, failure)
	local calls = 0
	state.override.xkb_state_new = function(real, keymap)
		calls = calls + 1
		if calls ~= nth then return real.xkb_state_new(keymap) end
		if failure then error(failure, 0) end
		return nil
	end
end

--- Raises when the library is asked for a key symbol.
local function refuse_symbols(state)
	state.override.xkb_state_key_get_one_sym = function() error("symbol lookup refused", 0) end
end




-- =========================================
-- =========================================
-- ======= 1/ The injection table ==========
-- =========================================
-- =========================================

--- One readable line per character: evdev code, level, modifiers.
local function steps(built)
	local lines = {}
	for char, step in pairs(built) do
		lines[char] = step.keycode .. " " .. step.level .. " " .. table.concat(step.mods, "+")
	end
	return lines
end

-- Characters whose group 1 step is not simply the key's first level.
local GROUP_ONE = {
	a = "30 1 ", A = "30 2 shift", ["æ"] = "30 3 altgr", ["Æ"] = "30 4 shift+altgr",
	["1"] = "2 1 ", ["!"] = "2 2 shift", ["4"] = "5 1 ", ["$"] = "5 2 shift",
	["<"] = "86 1 ", [">"] = "86 2 shift", ["§"] = "200 2 shift", ["®"] = "767 1 ",
}

-- Keys 1, 58 and 86 close the typing block; 59, 85 and 200 are outside it. Each
-- character sits on a shifted key inside and on a plain key outside.
local BLOCK_EDGES = table.concat({
	" key <ESC> {[x, onehalf]}; replace key <CAPS> {[x, sterling]}; key <LSGT> {[less, plusminus]};",
	" key <FK01> {[sterling]}; key <BIG0> {[plusminus, section]}; key <BIG3> {[onehalf]};",
	" key <BIG4> {[x, mu]}; key <BIG1> {[mu]};",
}, "\n")

local function injection_table()
	helpers.it("types each character with the cheapest chord of the active group", function()
		Native.with_keymap(function(capture)
			hold_and_lock(capture)
			local lines = steps(capture.inverse_table())
			for char, step in pairs(GROUP_ONE) do helpers.assert_eq(lines[char], step, char) end
			helpers.assert_eq(capture.select_group(1), true)
			lines = steps(capture.inverse_table())
			helpers.assert_eq(lines.a, "16 1 ", "group 2 moves a")
			helpers.assert_eq(lines.q, "30 1 ")
			helpers.assert_eq(lines["1"], "2 2 shift", "and shifts the digit")
		end)
	end)

	helpers.it("offers no control character, keypad key or unregistered key", function()
		Native.with_keymap(function(capture)
			local built = capture.inverse_table()
			helpers.assert_eq(built[" "].keycode, 57, "space is the first printable character")
			for char in pairs(built) do
				helpers.assert_true(char:byte(1) >= 32 and char:byte(1) ~= 127, "control character offered")
			end
			helpers.assert_nil(built["¼"], "a keypad key depends on NumLock")
			helpers.assert_nil(built["¥"], "evdev 768 is above what the virtual keyboard registers")
			helpers.assert_nil(built[""], "a dead key types nothing")
		end, { extra = " key <KP2> {[onequarter]}; key <SPCE> {[space]}; key <BKSP> {[BackSpace]};"
			.. " key <DELE> {[Delete]};" })
	end)

	helpers.it("prefers a shifted typing key to a plain key outside the typing block", function()
		Native.with_keymap(function(capture)
			local lines = steps(capture.inverse_table())
			helpers.assert_eq(lines["½"], "1 2 shift")
			helpers.assert_eq(lines["£"], "58 2 shift")
			helpers.assert_eq(lines["±"], "86 2 shift")
			helpers.assert_eq(lines["µ"], "767 1 ", "85 is no typing key: the plain key wins")
		end, { extra = BLOCK_EDGES, names = " <BIG3> = 209; <BIG4> = 93;" })
	end)

	helpers.it("skips a key whose state the library refuses", function()
		Native.with_keymap(function(capture, state)
			local complete = capture.inverse_table()
			helpers.assert_eq(complete["1"].keycode, 2)
			-- Escape is the first key of the typing block and the digit 1 the second.
			refuse_state(state, 2)
			local built = capture.inverse_table()
			helpers.assert_true(built["2"] ~= nil, "the keys after it are still read")
			helpers.assert_true(built["1"] == nil or built["1"].level > 1, "its plain character is missing")
		end)
	end)
end

helpers.describe("xkb_capture native: the injection table", injection_table)




-- =========================================
-- =========================================
-- ======= 2/ Plain sources ================
-- =========================================
-- =========================================

--- The four rows of one key: text per chord, and which chords are dead.
local function source_rows(capture, code)
	local rows = assert(capture.direct_sources({ code }))
	local lines = {}
	for index, row in ipairs(rows) do
		lines[index] = table.concat({ row.code, "'" .. row.text .. "'", table.concat(row.mods, "+"),
			row.plain and "plain" or "-", row.direct and "direct" or "-", row.dead and "dead" or "-" }, " ")
	end
	return lines
end

local function plain_sources()
	helpers.it("reports every chord of a key in the active group", function()
		Native.with_keymap(function(capture)
			hold_and_lock(capture)
			helpers.assert_eq(source_rows(capture, CODE.a), {
				"30 'a'  plain direct -", "30 'A' shift - - -",
				"30 'æ' altgr - - -", "30 'Æ' shift+altgr - - -" })
			helpers.assert_eq(source_rows(capture, CODE.six), {
				"7 '6'  plain direct -", "7 '' shift - - dead", "7 '6' altgr - - -", "7 '' shift+altgr - - dead" })
			helpers.assert_eq(source_rows(capture, CODE.dead)[1], "40 ''  plain - dead")
			helpers.assert_eq(source_rows(capture, CODE.shift)[1], "42 ''  plain - -", "a modifier types nothing")
		end)
		Native.with_keymap(function(capture)
			helpers.assert_eq(source_rows(capture, CODE.a)[1], "30 'q'  plain direct -")
			helpers.assert_eq(source_rows(capture, CODE.dead)[1], "40 'ù'  plain direct -")
		end, { prepare = function(state) state.desktop.group = 1 end })
	end)

	helpers.it("keeps the order of the request inside each chord", function()
		Native.with_keymap(function(capture)
			local texts = {}
			for index, row in ipairs(capture.direct_sources({ CODE.x, CODE.a })) do texts[index] = row.text end
			helpers.assert_eq(texts, { "x", "a", "X", "A", "x", "æ", "X", "Æ" })
		end)
	end)

	helpers.it("does not take a dead key's name for the next key", function()
		Native.with_keymap(function(capture, state)
			for _, length in ipairs({ -1, 0 }) do
				state.override.xkb_keysym_get_name = function(real, symbol, buffer, size)
					if symbol == ("a"):byte() then return length end
					return real.xkb_keysym_get_name(symbol, buffer, size)
				end
				local rows = capture.direct_sources({ CODE.dead, CODE.a })
				helpers.assert_eq(rows[1].dead, true)
				helpers.assert_eq(rows[2].dead, false)
			end
		end)
	end)

	helpers.it("releases its state when the library refuses midway", function()
		Native.with_keymap(function(capture, state)
			refuse_state(state, 2)
			local rows, reason = capture.direct_sources({ CODE.a })
			helpers.assert_nil(rows)
			helpers.assert_contains(reason, "xkb_state_new failed for direct sources")
			helpers.assert_eq(state.live.xkb_state_new, 1, "only the live state is left")
			state.override.xkb_state_new = nil
			refuse_symbols(state)
			rows, reason = capture.direct_sources({ CODE.a })
			helpers.assert_nil(rows)
			helpers.assert_eq(reason, "symbol lookup refused")
			helpers.assert_eq(state.live.xkb_state_new, 1)
		end)
	end)
end

helpers.describe("xkb_capture native: plain sources", plain_sources)




-- =========================================
-- =========================================
-- ======= 3/ The number row ===============
-- =========================================
-- =========================================

--- The ten texts of one CapsLock and Shift combination, joined.
local function row_text(rows, caps, shift)
	local texts = {}
	for _, row in ipairs(rows) do
		if row.caps == caps and row.shift == shift then texts[#texts + 1] = row.dead and "~" or row.text end
	end
	return table.concat(texts, " ")
end

--- Asserts the four lines of the number row as the fixture keymap defines them.
local function assert_row(capture, plain, shifted, caps, caps_shifted)
	local rows = assert(capture._capture_number_row_levels_for_test(NUMBER_ROW))
	helpers.assert_eq(#rows, 40)
	helpers.assert_eq(row_text(rows, false, false), plain)
	helpers.assert_eq(row_text(rows, false, true), shifted)
	helpers.assert_eq(row_text(rows, true, false), caps)
	helpers.assert_eq(row_text(rows, true, true), caps_shifted)
	return rows
end

-- Keymaps whose Shift key does more than Shift, or something else.
local FOREIGN_SHIFT = {
	{ "locks", " replace key <LFSH> {[Shift_Lock]};" },
	{ "is another modifier", " replace key <LFSH> {[ISO_Level3_Shift]};" },
}

local function number_row()
	helpers.it("reads each Shift and CapsLock level whatever is held or locked", function()
		Native.with_keymap(function(capture)
			local function assert_group_one()
				return assert_row(capture, "1 2 3 4 5 6 7 8 9 0", "! @ # $ % ~ & * ( )",
					"1 2 # 4 5 6 7 8 9 0", "! @ 3 $ % ~ & * ( )")
			end
			local rows = assert_group_one()
			helpers.assert_eq(rows[1], { code = 2, caps = false, shift = false, text = "1", keysym = 0x31, dead = false })
			helpers.assert_eq(rows[16], { code = 7, caps = false, shift = true, text = "", keysym = 0xfe52, dead = true })
			hold_and_lock(capture)
			assert_group_one()
		end)
	end)

	helpers.it("does not take a dead key's name for the next key", function()
		Native.with_keymap(function(capture, state)
			for _, length in ipairs({ -1, 0 }) do
				state.override.xkb_keysym_get_name = function(real, symbol, buffer, size)
					if symbol == ("&"):byte() then return length end
					return real.xkb_keysym_get_name(symbol, buffer, size)
				end
				local rows = capture._capture_number_row_levels_for_test(NUMBER_ROW)
				helpers.assert_eq({ rows[16].dead, rows[17].dead }, { true, false })
			end
		end)
	end)

	helpers.it("keeps the other locks and the active group", function()
		Native.with_keymap(function(capture)
			tap(capture, CODE.num)
			assert_row(capture, "1 2 3 $ 5 6 7 8 9 0", "! @ # 4 % ~ & * ( )",
				"1 2 # $ 5 6 7 8 9 0", "! @ 3 4 % ~ & * ( )")
			helpers.assert_eq(capture.select_group(1), true)
			assert_row(capture, "& 2 3 $ 5 6 7 8 9 0", "1 @ # 4 % ^ & * ( )",
				"& 2 # $ 5 6 7 8 9 0", "1 @ 3 4 % ^ & * ( )")
		end)
	end)

	for _, case in ipairs(FOREIGN_SHIFT) do
		helpers.it("refuses a layout whose Shift key " .. case[1], function()
			Native.with_keymap(function(capture)
				local rows, reason = capture._capture_number_row_levels_for_test(NUMBER_ROW)
				helpers.assert_nil(rows)
				helpers.assert_eq(reason, "number-row-shift-emitter-unverified")
			end, { extra = case[2] })
		end)
	end
end

helpers.describe("xkb_capture native: the number row", number_row)

local function number_row_refusals()
	helpers.it("refuses a layout whose Shift key also changes the group", function()
		Native.with_keymap(function(capture, state)
			-- libxkbcommon gained several actions per level after the oldest version
			-- supported, so the group of the pressed Shift key is answered here.
			local live = capture._capture_number_row_levels_for_test(NUMBER_ROW)
			helpers.assert_eq(#live, 40)
			local calls = 0
			state.override.xkb_state_serialize_layout = function(real, native_state, components)
				calls = calls + 1
				return calls == 2 and 1 or real.xkb_state_serialize_layout(native_state, components)
			end
			local rows, reason = capture._capture_number_row_levels_for_test(NUMBER_ROW)
			helpers.assert_nil(rows)
			helpers.assert_eq(reason, "number-row-shift-emitter-unverified")
		end)
	end)

	-- xkb_mod_index_t is unsigned and a state mask has 32 bits: 31 is the last
	-- index a mask can hold and XKB_MOD_INVALID is 0xffffffff.
	for _, case in ipairs({
		{ "Lock", 32, "number-row-lock-modifier-unavailable" },
		{ "Lock", 0xffffffff, "number-row-lock-modifier-unavailable" },
		{ "Shift", 32, "number-row-shift-modifier-unavailable" },
		{ "Shift", 0xffffffff, "number-row-shift-modifier-unavailable" },
		{ "Shift", 31, "number-row-shift-emitter-unverified" },
	}) do
		helpers.it("refuses " .. case[1] .. " at modifier index " .. case[2], function()
			Native.with_keymap(function(capture, state)
				state.override.xkb_keymap_mod_get_index = function(real, keymap, name)
					return name == case[1] and case[2] or real.xkb_keymap_mod_get_index(keymap, name)
				end
				local rows, reason = capture._capture_number_row_levels_for_test(NUMBER_ROW)
				helpers.assert_nil(rows)
				helpers.assert_eq(reason, case[3])
			end)
		end)
	end

	helpers.it("releases its states when the library refuses midway", function()
		for _, case in ipairs({ { 1, "number-row-shift-state-unavailable" },
			{ 3, "number-row-native-translation-refused" }, { 0, "number-row-native-translation-refused" } }) do
			Native.with_keymap(function(capture, state)
				refuse_state(state, case[1])
				if case[1] == 0 then refuse_symbols(state) end
				local rows, reason = capture._capture_number_row_levels_for_test(NUMBER_ROW)
				helpers.assert_nil(rows)
				helpers.assert_eq(reason, case[2])
				helpers.assert_eq(state.live.xkb_state_new, 1, "only the live state is left")
			end)
		end
	end)
end

helpers.describe("xkb_capture native: number row refusals", number_row_refusals)
