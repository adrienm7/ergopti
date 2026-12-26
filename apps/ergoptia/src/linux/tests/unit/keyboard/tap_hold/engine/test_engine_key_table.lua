--- tests/unit/keyboard/tap_hold/engine/test_engine_key_table.lua

--- ==============================================================================
--- MODULE: Tap-Hold Key Table (Linux)
--- DESCRIPTION:
--- The entry each configured key gets, the codes of the keys and chords set
--- apart on one keyboard, and which chord a press is, its repeats and release
--- staying what the press was.
--- ==============================================================================

local helpers = require("tests.helpers")

local Engine = require("tap_hold.engine.engine")
local KeyTable = require("tap_hold.engine.key_table")

local APART = 0x10000

local function engine(keys, over)
	local options = { keys = keys, tap_min_ms = 50, lone_tap_max_ms = 0, one_shot_timeout_ms = 2000,
		key_text = function() end, plan_text = function() end, one_shot_result = function() end }
	for name, value in pairs(over or {}) do options[name] = value end
	return Engine.new(options)
end

local function refused(build, message, note)
	local ok, err = pcall(build)
	helpers.assert_true(not ok and tostring(err):find(message, 1, true) ~= nil, tostring(note or message) .. ": " .. tostring(err))
	return tostring(err)
end

local function entry_cases()
	helpers.it("holds the right side's own modifier unless the left is forced", function()
		local function mods(key, value, forced) return KeyTable.modifier_codes(key, value, forced) end
		helpers.assert_eq({ mods("right_ctrl", "ctrl+shift"), mods("right_shift", "shift+alt_gr"), mods("caps_lock", "ctrl+alt+win") },
			{ { 97, 42 }, { 54, 100 }, { 29, 56, 125 } })
		helpers.assert_eq(mods("right_ctrl", "ctrl", { ctrl = true }), { 29 })
		local e = engine({ right_ctrl = { hold_modifier = "ctrl", hold_left_modifiers = "ctrl" },
			right_shift = { hold_modifier = "shift", hold_left_modifiers = 3 }, caps_lock = { hold_modifier = 3, tap_action = "copy" },
			tab = { hold_modifier = "", tap_action = "copy" } })
		helpers.assert_eq({ e.by_code[97].mods, e.by_code[54].mods, e.by_code[58].mods, e.by_code[15].mods }, { { 29 }, { 54 }, {}, {} })
		helpers.assert_eq({ e.by_code[58].holds_modifier, e.by_code[15].holds_modifier, e.by_code[97].holds_modifier },
			{ false, false, true })
		local err = refused(function() engine({ caps_lock = { hold_modifier = "meh" } }) end,
			"tap-hold key 'caps_lock': 'meh' is not a canonical hold modifier")
		helpers.assert_true(err:find("key_table%.lua:%d+: ") ~= nil, "it points at the entry that asked: " .. err)
	end)

	helpers.it("needs the layout's three doors for a one-shot Shift", function()
		for _, name in ipairs({ "key_text", "plan_text", "one_shot_result" }) do
			local err = refused(function()
				engine({ caps_lock = { tap_action = "one_shot_shift" } }, { [name] = 3 })
			end, "a one-shot Shift needs " .. name .. ": what a key types is the layout's to say")
			helpers.assert_true(err:find("engine%.lua:%d+: ") ~= nil, "it points at who built the entries: " .. err)
		end
		engine({ caps_lock = { tap_action = "copy" } }, { key_text = 3 })
	end)

	helpers.it("leaves a key alone when it only types itself, and reads an empty field as none", function()
		local e = engine({ left_shift = {}, left_ctrl = { tap_action = "" }, caps_lock = { hold_layer = "" },
			tab = { enabled = false, tap_action = "copy" }, enter = 3, unknown = { tap_action = "copy" } })
		helpers.assert_eq({ e.by_code[42], e.by_code[29], e.by_code[15], e.by_code[28], e.by_code[58] }, {})
		local instant = engine({ caps_lock = { hold_layer = "", tap_action = "copy" } }).by_code[58]
		helpers.assert_eq({ instant.instant, instant.layer }, { true })
		local odd = engine({ caps_lock = { tap_action = 3, hold_modifier = "ctrl" } })
		helpers.assert_eq(odd.by_code[58].tap, "")
	end)

	helpers.it("decides what types itself, what a layer swallows and what is pressed alone", function()
		local keys = { caps_lock = { tap_action = "caps_lock", hold_modifier = "ctrl" }, tab = { tap_action = "copy", hold_modifier = "alt" },
			space = { tap_action = "space", hold_layer = "nav" }, left_alt = { tap_action = "backspace", hold_layer = "nav" },
			left_shift = { tap_action = "one_shot_shift", hold_modifier = "shift" }, left_ctrl = { tap_action = "", hold_modifier = "ctrl" } }
		local e = engine(keys, { roll_keys = { "caps_lock", "tab", "space", "left_ctrl" } })
		helpers.assert_eq({ e.by_code[58].roll, e.by_code[15].roll, e.by_code[57].roll, e.by_code[29].roll, e.by_code[56].roll },
			{ true, false, true, true, false })
		helpers.assert_eq({ e.by_code[56].swallowed_on_layer, e.by_code[57].swallowed_on_layer }, { true, false })
		local alone = engine(keys)
		helpers.assert_eq({ alone.by_code[58].lone_modifier, alone.by_code[57].lone_modifier, alone.by_code[56].lone_modifier,
			alone.by_code[42].lone_modifier, alone.by_code[29].lone_modifier }, { true, false, false, false, true })
	end)

	helpers.it("rounds the delay to the millisecond, none being zero", function()
		local e = engine({ caps_lock = { hold_modifier = "ctrl", time_activation_seconds = 0.35 },
			tab = { hold_modifier = "alt", time_activation_seconds = 0.2004 }, enter = { hold_modifier = "ctrl" } })
		helpers.assert_eq({ e.by_code[58].threshold_ms, e.by_code[15].threshold_ms, e.by_code[28].threshold_ms }, { 350, 200, 0 })
		helpers.assert_eq(engine({ caps_lock = { hold_modifier = "ctrl", time_activation_seconds = 0.0016 } }).by_code[58].threshold_ms, 2)
	end)

	helpers.it("keeps Left Alt's one-shot Shift from firing while another modifier is down", function()
		local e = engine({ left_alt = { tap_action = "one_shot_shift" } })
		helpers.assert_eq(e.by_code[56].skip_while_down, { 97, 58, 42, 29 })
		helpers.assert_eq({ e.by_code[56].mods, e.by_code[56].tap_at_down, e.by_code[56].native_under_modifier }, { { 42 }, true, true })
	end)
end

local function own(evdev, config, typing)
	return { evdev = evdev, binding = "b" .. evdev, config = config, typing = typing }
end

--- Two keyboards: "a" sets keys, "b" sets chords only.
local function apart(over)
	local keyboards = {
		a = { keys = { caps_lock = own(58, { tap_action = "copy" }), KeyA = own(30, { tap_action = "enter", hold_modifier = "ctrl" }, true),
			KeyS = own(31, { tap_action = "paste" }, true), KeyD = own(32, { tap_action = "" }, true) }, chords = {} },
		b = { keys = {}, chords = {} },
	}
	local mods = { { "ctrl" }, { "alt" }, { "ctrl", "alt" }, { "shift" }, { "ctrl", "shift" }, { "alt", "shift" },
		{ "ctrl", "alt", "shift" }, { "super" } }
	for index, names in ipairs(mods) do
		local set = {}
		for _, name in ipairs(names) do set[name] = true end
		keyboards.b.chords[index] = { evdev = 30, mods = set, binding = "c" .. index, config = { tap_action = "copy" } }
	end
	keyboards.b.chords[#mods + 1] = { evdev = 31, mods = { meta = true, super = false, ctrl = true }, binding = "meta",
		config = { tap_action = "cut" } }
	local held = {}
	local options = { keyboards = keyboards, keyboard_of = function(source) return ({ A = "a", B = "b" })[source] end,
		held_modifiers = function() return held end }
	for name, value in pairs(over or {}) do options[name] = value end
	local e = engine({ caps_lock = { tap_action = "cut" } }, options)
	return e, held
end

local function apart_cases()
	helpers.it("gives each key set apart its own code, by the keyboards' order", function()
		local e = apart()
		helpers.assert_eq(KeyTable.FIRST_OWN_CODE, APART)
		helpers.assert_eq({ e:key_code(58, "A"), e:key_code(30, "A"), e:key_code(58, "B"), e:key_code(58, "C"), e:key_code(58) },
			{ APART + 58, APART + 30, 58, 58, 58 })
		helpers.assert_eq({ e:key_code(APART + 58, "B"), KeyTable.native(APART + 30), KeyTable.native(APART), KeyTable.native(767) },
			{ APART + 58, 30, 0, 767 })
		helpers.assert_eq({ e.by_code[APART + 58].tap, e.by_code[58].tap, e.by_code[APART + 58].binding }, { "copy", "cut", "b58" })
		helpers.assert_eq(e.by_code[APART + 58].typing, nil)
		local typed = e.by_code[APART + 30]
		helpers.assert_eq({ typed.typing, typed.native_under_modifier, typed.once, typed.key }, { true, true, false, 30 })
		helpers.assert_eq(e.by_code[APART + 31].once, true)
		helpers.assert_eq(e.by_code[APART + 32], nil, "a key that types itself and holds nothing is left alone")
		helpers.assert_eq(engine({}, { keyboards = {} }).keyboards, false)
	end)

	helpers.it("counts only a key that types as one of the typing keys", function()
		local keys = { caps_lock = own(58, { tap_action = "caps_lock", hold_modifier = "ctrl" }),
			KeyA = own(30, { tap_action = "", hold_modifier = "ctrl" }, true) }
		local e = engine({}, { keyboards = { a = { keys = keys } }, keyboard_of = function() return "a" end })
		helpers.assert_eq({ e.by_code[APART + 58].roll, e.by_code[APART + 30].roll }, { false, true })
	end)

	helpers.it("asks for no keyboard without a source, or when none is set apart", function()
		helpers.assert_eq(engine({}):key_code(30, "A"), 30)
		local e = apart({ keyboard_of = function(source) assert(source ~= nil, "a source") return "a" end })
		helpers.assert_eq({ e:key_code(58), e:key_code(58, "x") }, { 58, APART + 58 })
	end)

	helpers.it("needs the held modifiers for chords, the keyboard of a source, and each key's code", function()
		local err = refused(function() apart({ held_modifiers = 3 }) end, "a chord needs held_modifiers")
		helpers.assert_true(err:find("engine%.lua:%d+: ") ~= nil, err)
		err = refused(function() apart({ keyboard_of = 3 }) end, "a keyboard set apart needs keyboard_of")
		helpers.assert_true(err:find("engine%.lua:%d+: ") ~= nil, err)
		refused(function()
			engine({}, { keyboards = { a = { keys = { KeyA = { config = {} } } } }, keyboard_of = function() end })
		end, "a key set apart needs its evdev code")
		engine({}, { keyboards = { a = { keys = {} } }, keyboard_of = function() end })
	end)

end

local function chord_cases()
	helpers.it("numbers the chords after the keyboards, each with its own modifiers", function()
		local e, held = apart()
		local seen = {}
		for _, combination in ipairs({ { "ctrl" }, { "alt" }, { "ctrl", "alt" }, { "shift" }, { "ctrl", "shift" }, { "alt", "shift" },
			{ "ctrl", "alt", "shift" }, { "super" } }) do
			for name in pairs(held) do held[name] = nil end
			for _, name in ipairs(combination) do held[name] = true end
			local code = KeyTable.event_code(e, 30, "B", 1)
			helpers.assert_true(code >= APART and seen[code] == nil, table.concat(combination, "+"))
			seen[code] = true
			helpers.assert_eq(e.by_code[code].binding, "c" .. (function()
				local count = 0
				for _ in pairs(seen) do count = count + 1 end
				return count
			end)())
			helpers.assert_eq({ e.by_code[code].chord, KeyTable.native(code) }, { true, 30 })
		end
		local codes = {}
		for code in pairs(seen) do codes[#codes + 1] = code end
		table.sort(codes)
		helpers.assert_eq({ codes[1], codes[#codes] }, { 3 * APART + 30, 10 * APART + 30 })
		for name in pairs(held) do held[name] = nil end
		held.meta, held.ctrl = true, true
		helpers.assert_eq(e.by_code[KeyTable.event_code(e, 31, "B", 1)].binding, "meta")
		held.altgr = true
		helpers.assert_eq(KeyTable.event_code(e, 30, "B", 1), 30, "Ctrl with AltGr picks a level, never a chord")
	end)

	helpers.it("keeps a press what it was until it comes up, whatever is held meanwhile", function()
		local e, held = apart()
		held.ctrl = true
		local chord = KeyTable.event_code(e, 30, "B", 1)
		held.ctrl = nil
		helpers.assert_eq({ KeyTable.event_code(e, 30, "B", 2), e:key_code(30, "B") }, { chord, chord })
		helpers.assert_eq(KeyTable.event_code(e, 30, "B", 0), chord)
		helpers.assert_eq({ e:key_code(30, "B"), KeyTable.event_code(e, 30, "B", 2) }, { 30, 30 })
		held.ctrl = true
		helpers.assert_eq(KeyTable.event_code(e, 30, "B", 1), chord)
		held.ctrl = nil
		helpers.assert_eq(KeyTable.event_code(e, 30, "B", 1), 30, "a press whose release was lost is judged anew")
		helpers.assert_eq({ KeyTable.event_code(e, 30, nil, 1), KeyTable.event_code(e, chord, "B", 1) }, { 30, chord })
		helpers.assert_eq({ KeyTable.event_code(e, 30, "C", 1), KeyTable.event_code(e, 58, "A", 1) }, { 30, APART + 58 })
		local plain = engine({}, { keyboards = { a = { keys = { KeyA = own(30, { tap_action = "copy" }) } } },
			keyboard_of = function() return "a" end })
		helpers.assert_eq(KeyTable.event_code(plain, 30, "A", 1), APART + 30)
	end)
end

helpers.describe("tap-hold key table: entries (engine-key-table)", entry_cases)
helpers.describe("tap-hold key table: keyboards set apart (engine-key-table)", apart_cases)
helpers.describe("tap-hold key table: chords (engine-key-table)", chord_cases)
