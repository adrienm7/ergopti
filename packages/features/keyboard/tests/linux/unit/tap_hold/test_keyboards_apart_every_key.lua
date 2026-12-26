--- tests/unit/keyboard/tap_hold/test_keyboards_apart_every_key.lua

--- ==============================================================================
--- MODULE: Any Key Set Apart On One Keyboard (Linux)
--- DESCRIPTION:
--- A small second keyboard serves as a shortcut pad: a key outside the tap-hold
--- catalogue runs an action on it, through the real hook, manager and engine.
--- Source "a" is any keyboard, source "b" the pad.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.keyboard.tap_dance_session")

local DOWN, UP, REPEAT = 1, 0, 2
local CAPS, LCTRL, LSHIFT, RALT, KEY_A, KEY_B, F13, PLAY = 58, 29, 42, 100, 30, 48, 183, 164
local PAD = "046d_c31c"

--- The table of a key of the pad.
local function own(code, fields) return "[keyboards." .. PAD .. ".keys." .. code .. "]\n" .. fields .. "\n" end

local function with_pad(text, body, config)
	Session.with_session(Session.HEAD .. text, body, config, { b = PAD })
end

--- The events of one key struck for `ms` at `at` on a keyboard.
local function tap(code, at, source, ms) return { code, DOWN, at, source }, { code, UP, at + (ms or 40), source } end

--- The rows of a key typed.
local function typed(code) return code .. ":1 " .. code .. ":0" end

helpers.describe("any key set apart on one keyboard (keyboards-apart-every-key)", function()
	helpers.it("a letter runs its action there and types itself elsewhere", function()
		with_pad(own("KeyA", 'tap_action = "copy"'), function(drive, s)
			local down, up = tap(KEY_A, 0, "b")
			local sent, actions = drive({ down, up })
			helpers.assert_eq(sent, "", "the letter is not typed")
			helpers.assert_eq(actions, "copy")
			helpers.assert_eq(s.actions[1][2], "tap_hold__" .. PAD .. "__KeyA")
			down, up = tap(KEY_A, 1000, "a")
			sent, actions = drive({ down, up })
			helpers.assert_eq(sent, typed(KEY_A))
			helpers.assert_eq(actions, "")
			down, up = tap(KEY_B, 2000, "b")
			helpers.assert_eq((drive({ down, up })), typed(KEY_B), "the pad's other keys type")
		end)
	end)

	helpers.it("acts at the press, however long it is held", function()
		with_pad(own("KeyA", 'tap_action = "copy"'), function(drive)
			local _, actions = drive({ { KEY_A, DOWN, 0, "b" } })
			helpers.assert_eq(actions, "copy")
			local sent, later = drive({ { KEY_A, UP, 900, "b" } })
			helpers.assert_eq({ sent, later }, { "", "" })
		end)
	end)

	helpers.it("runs once while it is held down, and repeats a tap that is a key", function()
		local held = function(at) return { { KEY_A, DOWN, at, "b" }, { KEY_A, REPEAT, at + 300, "b" }, { KEY_A, REPEAT, at + 330, "b" },
			{ KEY_A, UP, at + 350, "b" } } end
		with_pad(own("KeyA", 'tap_action = "copy"'), function(drive)
			local _, actions = drive(held(0))
			helpers.assert_eq(actions, "copy")
		end)
		with_pad(own("KeyA", 'tap_action = "backspace"'), function(drive)
			helpers.assert_eq((drive(held(0))), "14:1 14:0 14:1 14:0 14:1 14:0")
		end)
	end)
end)

helpers.describe("a key set apart under a modifier, and with a hold (keyboards-apart-every-key)", function()
	helpers.it("is itself while a modifier is held: Ctrl + A stays Ctrl + A", function()
		with_pad(own("KeyA", 'tap_action = "copy"'), function(drive)
			for index, modifier in ipairs({ LCTRL, LSHIFT, RALT }) do
				for at, held_on in ipairs({ "a", "b" }) do
					local start = index * 10000 + at * 1000
					local sent, actions = drive({ { modifier, DOWN, start, held_on }, { KEY_A, DOWN, start + 40, "b" },
						{ KEY_A, UP, start + 80, "b" }, { modifier, UP, start + 120, held_on } })
					helpers.assert_eq(sent, modifier .. ":1 " .. typed(KEY_A) .. " " .. modifier .. ":0", modifier .. " on " .. held_on)
					helpers.assert_eq(actions, "")
				end
			end
		end)
	end)

	helpers.it("is itself under a modifier another tap-hold key holds", function()
		with_pad('[tap_hold.keys.caps_lock]\nhold_modifier = "ctrl"\n' .. own("KeyA", 'tap_action = "copy"'), function(drive)
			local sent, actions = drive({ { CAPS, DOWN, 0, "a" }, { KEY_A, DOWN, 60, "b" }, { KEY_A, UP, 90, "b" }, { CAPS, UP, 500, "a" } })
			helpers.assert_eq(sent, LCTRL .. ":1 " .. typed(KEY_A) .. " " .. LCTRL .. ":0")
			helpers.assert_eq(actions, "")
		end)
	end)

	helpers.it("a letter with a hold still types, and holds once kept down", function()
		with_pad(own("KeyA", 'hold_modifier = "ctrl"'), function(drive)
			local down, up = tap(KEY_A, 0, "b")
			helpers.assert_eq((drive({ down, up })), typed(KEY_A))
			local sent = drive({ { KEY_A, DOWN, 1000, "b" }, { false, nil, 1300 }, { KEY_B, DOWN, 1320, "a" }, { KEY_B, UP, 1360, "a" },
				{ KEY_A, UP, 1400, "b" } })
			helpers.assert_eq(sent, LCTRL .. ":1 " .. typed(KEY_B) .. " " .. LCTRL .. ":0")
		end)
	end)

	helpers.it("a letter with a hold rolled over another one types both, in order", function()
		with_pad(own("KeyA", 'hold_modifier = "ctrl"'), function(drive)
			helpers.assert_eq((drive({ { KEY_A, DOWN, 0, "b" }, { KEY_B, DOWN, 60, "b" }, { KEY_A, UP, 90, "b" }, { KEY_B, UP, 130, "b" } })),
				"30:1 30:0 48:1 48:0")
		end)
	end)

	helpers.it("counts the taps of a letter, and leaves it alone under Ctrl", function()
		with_pad(own("KeyA", 'tap_action = "copy"\ntap_action_2 = "select_all"'), function(drive)
			local _, actions = drive({ { KEY_A, DOWN, 0, "b" }, { KEY_A, UP, 40, "b" }, { KEY_A, DOWN, 90, "b" }, { KEY_A, UP, 130, "b" },
				{ false, nil, 900 } })
			helpers.assert_eq(actions:match("%S+$"), "select_all")
			local sent, none = drive({ { LCTRL, DOWN, 2000, "a" }, { KEY_A, DOWN, 2040, "b" }, { KEY_A, UP, 2080, "b" }, { LCTRL, UP, 2120, "a" } })
			helpers.assert_eq(sent, "29:1 " .. typed(KEY_A) .. " 29:0")
			helpers.assert_eq(none, "")
		end)
	end)
end)

helpers.describe("the keys no layout types (keyboards-apart-every-key)", function()
	helpers.it("takes the keys no layout types: F13 and a media key", function()
		with_pad(own("F13", 'tap_action = "copy"') .. own("MediaPlayPause", 'tap_action = "paste"'), function(drive)
			local down, up = tap(F13, 0, "b")
			local play, played = tap(PLAY, 1000, "b")
			local sent, actions = drive({ down, up, play, played })
			helpers.assert_eq(sent, "")
			helpers.assert_eq(actions, "copy paste")
		end)
	end)

	helpers.it("takes a key with no name, by its HID usage, a chord of it too (keyboards-apart-usage)", function()
		local WORD_PROCESSOR = 0x1a5
		with_pad(own("usage_000c_0184", 'tap_action = "copy"') .. "[keyboards." .. PAD .. ".chords]\nctrl_usage_000c_0184 = \"paste\"\n",
			function(drive)
				local down, up = tap(WORD_PROCESSOR, 0, "b")
				local sent, actions = drive({ down, up })
				helpers.assert_eq(sent, "")
				helpers.assert_eq(actions, "copy")
				down, up = tap(WORD_PROCESSOR, 1000, "a")
				sent, actions = drive({ down, up })
				helpers.assert_eq(sent, typed(WORD_PROCESSOR), "the other keyboards keep it")
				helpers.assert_eq(actions, "")
				down, up = tap(WORD_PROCESSOR, 2100, "b")
				_, actions = drive({ { LCTRL, DOWN, 2000, "b" }, down, up, { LCTRL, UP, 2200, "b" } })
				helpers.assert_eq(actions, "paste")
			end)
	end)

	helpers.it("names the key pressed by its usage when it has no code (keyboards-apart-usage)", function()
		local Apart = require("tap_hold.engine.keyboards_apart")
		local function read_shared(path)
			local fh = assert(io.open(require("core.fs.engine.paths").shared(path), "rb"))
			local text = fh:read("*a")
			fh:close()
			return text
		end
		helpers.assert_eq(Apart.usage_of(0x1a5, read_shared), "usage_000c_0184")
		helpers.assert_nil(Apart.usage_of(KEY_A, read_shared), "KeyA has a name")
		helpers.assert_nil(Apart.usage_of(PLAY, read_shared))
		helpers.assert_nil(Apart.usage_of(240, read_shared), "the kernel's unknown key is no key in particular")
	end)

	helpers.it("an unknown key stays the keyboard's, and the others run", function()
		with_pad(own("usage_ff00_0192", 'tap_action = "cut"') .. own("KeyA", 'tap_action = "copy"'), function(drive)
			local down, up = tap(KEY_A, 0, "b")
			local _, actions = drive({ down, up })
			helpers.assert_eq(actions, "copy")
		end)
	end)
end)

--- The table of the pad's chords.
local function chords(lines) return "[keyboards." .. PAD .. ".chords]\n" .. lines .. "\n" end

--- Ctrl held on one keyboard while A is struck on another.
local function ctrl_a(at, source, ctrl_on)
	return { { LCTRL, DOWN, at, ctrl_on or source }, { KEY_A, DOWN, at + 40, source }, { KEY_A, UP, at + 80, source },
		{ LCTRL, UP, at + 120, ctrl_on or source } }
end
local CTRL_A = "29:1 30:1 30:0 29:0"

helpers.describe("a chord set apart on one keyboard (keyboards-apart-chords)", function()
	helpers.it("runs there, whichever keyboard holds the modifier, and stays itself elsewhere", function()
		with_pad(chords('ctrl_KeyA = "copy"'), function(drive, s)
			local sent, actions = drive(ctrl_a(0, "b"))
			helpers.assert_eq({ sent, actions }, { "29:1 29:0", "copy" })
			helpers.assert_eq(s.actions[1][2], "tap_hold__" .. PAD .. "__ctrl_KeyA")
			sent, actions = drive(ctrl_a(1000, "b", "a"))
			helpers.assert_eq({ sent, actions }, { "29:1 29:0", "copy" })
			sent, actions = drive(ctrl_a(2000, "a"))
			helpers.assert_eq({ sent, actions }, { CTRL_A, "" })
		end)
	end)

	helpers.it("needs exactly its modifiers, and leaves the key alone without them", function()
		with_pad(chords('ctrl_KeyA = "copy"'), function(drive)
			local down, up = tap(KEY_A, 0, "b")
			helpers.assert_eq((drive({ down, up })), typed(KEY_A))
			for index, extra in ipairs({ LSHIFT, RALT }) do
				local at = index * 1000
				local _, actions = drive({ { extra, DOWN, at, "b" }, { LCTRL, DOWN, at + 20, "b" }, { KEY_A, DOWN, at + 40, "b" },
					{ KEY_A, UP, at + 80, "b" }, { LCTRL, UP, at + 100, "b" }, { extra, UP, at + 120, "b" } })
				helpers.assert_eq(actions, "", tostring(extra))
			end
		end)
	end)

	helpers.it("stands beside the key's own setting", function()
		with_pad(own("KeyA", 'tap_action = "paste"') .. chords('ctrl_KeyA = "copy"\nctrl_shift_KeyA = "cut"'), function(drive)
			local down, up = tap(KEY_A, 0, "b")
			local _, actions = drive({ down, up })
			helpers.assert_eq(actions, "paste")
			_, actions = drive(ctrl_a(1000, "b"))
			helpers.assert_eq(actions, "copy")
			_, actions = drive({ { LCTRL, DOWN, 2000, "b" }, { LSHIFT, DOWN, 2020, "b" }, { KEY_A, DOWN, 2040, "b" },
				{ KEY_A, UP, 2080, "b" }, { LSHIFT, UP, 2100, "b" }, { LCTRL, UP, 2120, "b" } })
			helpers.assert_eq(actions, "cut")
		end)
	end)
end)

helpers.describe("a chord among the other rules (keyboards-apart-chords)", function()
	helpers.it("stays one press when Ctrl comes up first, and a letter down before Ctrl stays a letter", function()
		with_pad(own("KeyA", 'tap_action = "paste"') .. chords('ctrl_KeyA = "copy"'), function(drive)
			local sent, actions = drive({ { LCTRL, DOWN, 0, "b" }, { KEY_A, DOWN, 40, "b" }, { LCTRL, UP, 60, "b" },
				{ KEY_A, REPEAT, 400, "b" }, { KEY_A, UP, 450, "b" } })
			helpers.assert_eq({ sent, actions }, { "29:1 29:0", "copy" })
		end)
		with_pad(chords('ctrl_KeyA = "copy"'), function(drive)
			local sent, actions = drive({ { KEY_A, DOWN, 0, "b" }, { LCTRL, DOWN, 40, "b" }, { KEY_A, UP, 80, "b" }, { LCTRL, UP, 120, "b" } })
			helpers.assert_eq({ sent, actions }, { "30:1 29:1 30:0 29:0", "" }, "no key is left down")
		end)
	end)

	helpers.it("works on the keys that are themselves under a modifier, and on a tap-hold key", function()
		with_pad('[tap_hold.keys.caps_lock]\ntap_action = "paste"\n' .. chords('ctrl_Space = "copy"\nctrl_CapsLock = "cut"'), function(drive)
			for at, case in ipairs({ { 57, "copy" }, { CAPS, "cut" } }) do
				local _, actions = drive({ { LCTRL, DOWN, at * 1000, "b" }, { case[1], DOWN, at * 1000 + 40, "b" },
					{ case[1], UP, at * 1000 + 80, "b" }, { LCTRL, UP, at * 1000 + 120, "b" } })
				helpers.assert_eq(actions, case[2])
			end
		end)
	end)

	helpers.it("types the key it is set to without the modifiers held", function()
		with_pad(chords('ctrl_KeyA = "enter"'), function(drive)
			helpers.assert_eq((drive(ctrl_a(0, "b"))), "29:1 29:0 28:1 28:0 29:1 29:0")
		end)
	end)

	helpers.it("runs beside a key combination", function()
		with_pad(chords('ctrl_KeyA = "copy"'), function(drive)
			local _, actions = drive(ctrl_a(0, "b"))
			helpers.assert_eq(actions, "copy")
			_, actions = drive({ { CAPS, DOWN, 1000, "b" }, { 1, DOWN, 1100, "b" }, { 1, UP, 1160, "b" }, { CAPS, UP, 1220, "b" } })
			helpers.assert_eq(actions, "cut")
		end, '[shortcuts.key_combination_taps]\ncaps_lock_then_escape = "cut"\n')
	end)

	helpers.it("the manager answers for its action, and a refused chord leaves the others", function()
		with_pad(chords('ctrl_KeyA = "copy"\nctrl_ShiftLeft = "cut"\nshift_ctrl_KeyB = "cut"'), function(drive, s)
			helpers.assert_eq(s.manager.get_tap_action(PAD .. "__ctrl_KeyA"), "copy")
			helpers.assert_nil(s.manager.get_tap_action(PAD .. "__ctrl_ShiftLeft"))
			local _, actions = drive(ctrl_a(0, "b"))
			helpers.assert_eq(actions, "copy")
		end)
	end)
end)

helpers.describe("the registry of the keys only a keyboard set apart names (keyboards-apart-registry)", function()
	helpers.it("gives the usages of the named keys the same evdev codes", function()
		local decode = require("core.text.engine.json").decode
		local function keys_of(path)
			local fh = assert(io.open(require("core.fs.engine.paths").shared(path), "rb"))
			local keys = decode(fh:read("*a")).keys
			fh:close()
			return keys
		end
		local usages, typed_keys = keys_of("tap_hold/data/hid_usage_keys.json"), keys_of("layouts/data/keycodes/physical_keys.json")
		local others = keys_of("tap_hold/data/keyboard_only_keys.json")
		for usage, code in pairs({ usage_0007_0004 = "KeyA", usage_0007_0039 = "CapsLock", usage_0007_0068 = "F13",
			usage_000c_00cd = "MediaPlayPause", usage_000c_0192 = "LaunchApp2", usage_000c_0224 = "BrowserBack" }) do
			helpers.assert_eq(usages[usage], (typed_keys[code] or others[code]).evdev, code)
		end
		for usage in pairs(usages) do helpers.assert_true(require("tap_hold.engine.keyboards").parse_usage(usage) ~= nil, usage) end
	end)

	helpers.it("names no key twice, by its code or by its evdev code", function()
		local Json, seen = require("core.text.engine.json"), {}
		local Keyboards = require("tap_hold.engine.keyboards")
		for _, path in ipairs({ "layouts/data/keycodes/physical_keys.json", "tap_hold/data/keyboard_only_keys.json" }) do
			local fh = assert(io.open(require("core.fs.engine.paths").shared(path), "rb"))
			local keys = Json.decode(fh:read("*a")).keys
			fh:close()
			for code, record in pairs(keys) do
				if (record.kind or "key") == "key" then
					helpers.assert_true(Keyboards.is_key(code), code)
					helpers.assert_nil(seen[code], code)
					helpers.assert_nil(seen[record.evdev], code .. " shares its evdev code")
					seen[code], seen[record.evdev] = true, code
				end
			end
		end
	end)
end)
