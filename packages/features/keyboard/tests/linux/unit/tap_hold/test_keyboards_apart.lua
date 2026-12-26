--- tests/unit/keyboard/tap_hold/test_keyboards_apart.lua

--- ==============================================================================
--- MODULE: Keys Set Apart On One Keyboard (Linux)
--- DESCRIPTION:
--- The same key does something else on the keyboard a `[keyboards]` table of
--- tap_hold.toml names, through the real hook, manager and engine: source "a"
--- is any keyboard, source "b" the one set apart.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.keyboard.tap_dance_session")
local HEAD = Session.HEAD

local DOWN, UP = 1, 0
local CAPS, LCTRL, LSHIFT, SPACE, ESC, KEY_A = 58, 29, 42, 57, 1, 30
local PAD = "046d_c31c"

-- CapsLock: copy / Ctrl everywhere, paste / Shift on the pad.
local GENERAL = HEAD .. '[tap_hold.keys.caps_lock]\ntap_action = "copy"\nhold_modifier = "ctrl"\n'
local APART = '[keyboards.' .. PAD .. ']\nname = "Pad"\n[keyboards.' .. PAD .. '.keys.CapsLock]\n'
	.. 'tap_action = "paste"\nhold_modifier = "shift"\n'

local function with_pad(text, body, config)
	Session.with_session(text, body, config, { b = PAD })
end

local function row(code, value) return code .. ":" .. value end
local function rows(...) return table.concat({ ... }, " ") end

helpers.describe("a key set apart on one keyboard (keyboards-apart)", function()
	helpers.it("taps its own action there and the general one elsewhere", function()
		with_pad(GENERAL .. APART, function(drive, s)
			local _, actions = drive({ { CAPS, DOWN, 0, "a" }, { CAPS, UP, 60, "a" } })
			helpers.assert_eq(actions, "copy")
			_, actions = drive({ { CAPS, DOWN, 1000, "b" }, { CAPS, UP, 1060, "b" } })
			helpers.assert_eq(actions, "paste")
			helpers.assert_eq(s.actions[1][2], "tap_hold__caps_lock", "a general binding keeps its name")
			helpers.assert_eq(s.actions[2][2], "tap_hold__" .. PAD .. "__CapsLock", "the other names its keyboard")
		end)
	end)

	helpers.it("holds its own modifier there and sends evdev codes only", function()
		with_pad(GENERAL .. APART, function(drive)
			local sent = drive({ { CAPS, DOWN, 0, "b" }, { KEY_A, DOWN, 40, "b" }, { KEY_A, UP, 60, "b" }, { CAPS, UP, 90, "b" } })
			helpers.assert_eq(sent, rows(row(LSHIFT, 1), row(KEY_A, 1), row(KEY_A, 0), row(LSHIFT, 0)))
			sent = drive({ { CAPS, DOWN, 1000, "a" }, { KEY_A, DOWN, 1040, "a" }, { KEY_A, UP, 1060, "a" }, { CAPS, UP, 1090, "a" } })
			helpers.assert_eq(sent, rows(row(LCTRL, 1), row(KEY_A, 1), row(KEY_A, 0), row(LCTRL, 0)))
		end)
	end)

	helpers.it("a hold on one keyboard acts on a key struck on the other", function()
		with_pad(GENERAL .. APART, function(drive)
			local sent, actions = drive({ { CAPS, DOWN, 0, "b" }, { KEY_A, DOWN, 40, "a" }, { KEY_A, UP, 60, "a" }, { CAPS, UP, 90, "b" } })
			helpers.assert_eq(sent, rows(row(LSHIFT, 1), row(KEY_A, 1), row(KEY_A, 0), row(LSHIFT, 0)))
			helpers.assert_eq(actions, "", "used in a chord, it is no tap")
		end)
	end)

	helpers.it("the key held on both keyboards at once keeps each hold until its own release", function()
		with_pad(GENERAL .. APART, function(drive)
			local sent, actions = drive({ { CAPS, DOWN, 0, "a" }, { CAPS, DOWN, 40, "b" }, { CAPS, UP, 80, "a" },
				{ KEY_A, DOWN, 100, "a" }, { KEY_A, UP, 120, "a" }, { CAPS, UP, 150, "b" } })
			helpers.assert_eq(sent, rows(row(LCTRL, 1), row(LSHIFT, 1), row(LCTRL, 0), row(KEY_A, 1), row(KEY_A, 0), row(LSHIFT, 0)))
			helpers.assert_eq(actions, "")
		end)
	end)
end)

helpers.describe("the whole key is replaced (keyboards-apart-whole)", function()
	helpers.it("replaces the whole key: nothing of the general one shows through", function()
		with_pad(GENERAL .. '[keyboards.' .. PAD .. '.keys.CapsLock]\ntap_action = "paste"\n', function(drive)
			local sent, actions = drive({ { CAPS, DOWN, 0, "b" }, { KEY_A, DOWN, 40, "b" }, { KEY_A, UP, 60, "b" }, { CAPS, UP, 90, "b" } })
			helpers.assert_eq(sent, rows(row(KEY_A, 1), row(KEY_A, 0)), "no Ctrl from the general hold")
			helpers.assert_eq(actions, "paste")
		end)
	end)

	helpers.it("an empty entry gives the key back to that keyboard", function()
		with_pad(GENERAL .. '[keyboards.' .. PAD .. '.keys.CapsLock]\nenabled = false\n', function(drive)
			local sent, actions = drive({ { CAPS, DOWN, 0, "b" }, { CAPS, UP, 60, "b" } })
			helpers.assert_eq(sent, rows(row(CAPS, 1), row(CAPS, 0)))
			helpers.assert_eq(actions, "")
			_, actions = drive({ { CAPS, DOWN, 1000, "a" }, { CAPS, UP, 1060, "a" } })
			helpers.assert_eq(actions, "copy")
		end)
	end)

	helpers.it("sets a key apart that no other keyboard configures", function()
		with_pad(HEAD .. '[keyboards.' .. PAD .. '.keys.Escape]\ntap_action = "cut"\n', function(drive)
			local sent, actions = drive({ { ESC, DOWN, 0, "b" }, { ESC, UP, 40, "b" }, { ESC, DOWN, 1000, "a" }, { ESC, UP, 1040, "a" } })
			helpers.assert_eq(actions, "cut")
			helpers.assert_eq(sent, rows(row(ESC, 1), row(ESC, 0)), "only the other keyboard types Escape")
		end)
	end)

	helpers.it("a typing key with a hold types its own evdev code", function()
		with_pad(HEAD .. '[keyboards.' .. PAD .. '.keys.Space]\nhold_modifier = "ctrl"\n', function(drive)
			local sent = drive({ { SPACE, DOWN, 0, "b" }, { SPACE, UP, 40, "b" }, { false, nil, 400 } })
			helpers.assert_eq(sent, rows(row(SPACE, 1), row(SPACE, 0)))
			sent = drive({ { SPACE, DOWN, 1000, "b" }, { KEY_A, DOWN, 1040, "a" }, { KEY_A, UP, 1080, "a" }, { SPACE, UP, 1120, "b" } })
			helpers.assert_eq(sent, rows(row(LCTRL, 1), row(KEY_A, 1), row(KEY_A, 0), row(LCTRL, 0)), "replayed under its hold")
		end)
	end)
end)

helpers.describe("a key set apart among the engine's other rules (keyboards-apart-rules)", function()
	helpers.it("types itself under a one-shot Shift armed on the other keyboard, and on the layer", function()
		local Engine = helpers.load_module("tap_hold.engine.engine")
		local RCTRL, TAB, KEY_LEFT = 97, 15, 105
		local engine = Engine.new({ tap_min_ms = 0, lone_tap_max_ms = 0, one_shot_timeout_ms = 1000,
			keys = { right_ctrl = { tap_action = "one_shot_shift", hold_modifier = "shift", time_activation_seconds = 0.2 },
				caps_lock = { hold_layer = "nav", time_activation_seconds = 0.2 } },
			nav_layer = { [TAB] = { mods = {}, keys = { KEY_LEFT } } },
			keyboards = { [PAD] = { keys = {
				space = { evdev = SPACE, binding = "tap_hold__pad__Space", config = { enabled = false } },
				tab = { evdev = TAB, binding = "tap_hold__pad__Tab", config = { tap_action = "copy", time_activation_seconds = 0.2 } } } } },
			keyboard_of = function(source) return source == "b" and PAD or nil end,
			key_text = function(code) return code == SPACE and "z" or nil end,
			plan_text = function() return { { keycode = SPACE, mods = { "shift" } } } end,
			one_shot_result = function() return nil end })
		local function run(steps)
			local sent = {}
			for _, step in ipairs(steps) do
				for _, event in ipairs(engine:process(step[1], step[2], step[3], { source = step[4], generation = 1 }) or {}) do
					sent[#sent + 1] = row(event.code, event.value)
				end
			end
			return table.concat(sent, " ")
		end
		run({ { RCTRL, DOWN, 0, "a" }, { RCTRL, UP, 60, "a" } })
		helpers.assert_eq(run({ { SPACE, DOWN, 100, "b" }, { SPACE, 2, 400, "b" }, { SPACE, UP, 500, "b" } }),
			rows(row(LSHIFT, 1), row(SPACE, 1), row(SPACE, 2), row(SPACE, 0), row(LSHIFT, 0)))
		helpers.assert_eq(run({ { CAPS, DOWN, 1000, "a" }, { TAB, DOWN, 1050, "b" }, { TAB, UP, 1100, "b" }, { CAPS, UP, 1200, "a" } }),
			rows(row(KEY_LEFT, 1), row(KEY_LEFT, 0)), "the held layer takes the key, as on any keyboard")
	end)

	helpers.it("counts the taps of each keyboard apart", function()
		local dance = '[keyboards.' .. PAD .. '.keys.CapsLock]\ntap_action = "copy"\nhold_modifier = "ctrl"\n'
			.. 'tap_action_2 = "paste"\nhold_after_taps_1 = "ctrl"\n'
		with_pad(HEAD .. dance, function(drive, s)
			local _, actions = drive({ { CAPS, DOWN, 0, "b" }, { CAPS, UP, 50, "b" }, { CAPS, DOWN, 100, "b" }, { CAPS, UP, 150, "b" }, { false, nil, 600 } })
			helpers.assert_eq(actions, "paste")
			helpers.assert_eq(s.actions[1][2], "tap_hold__" .. PAD .. "__CapsLock")
			local sent
			sent, actions = drive({ { CAPS, DOWN, 1000, "a" }, { CAPS, UP, 1050, "a" }, { false, nil, 1600 } })
			helpers.assert_eq(sent .. actions, rows(row(CAPS, 1), row(CAPS, 0)), "the other keyboard has no dance")
		end)
	end)

	helpers.it("a key combination is common to every keyboard and keeps the key's own tap from running", function()
		with_pad(GENERAL .. APART, function(drive)
			local _, actions = drive({ { CAPS, DOWN, 0, "b" }, { ESC, DOWN, 60, "b" }, { ESC, UP, 100, "b" }, { CAPS, UP, 140, "b" } })
			helpers.assert_eq(actions, "cut")
			_, actions = drive({ { CAPS, DOWN, 1000, "b" }, { CAPS, UP, 1060, "b" } })
			helpers.assert_eq(actions, "paste", "and the key alone is still the pad's")
		end, '[shortcuts.key_combination_taps]\ncaps_lock_then_escape = "cut"\n')
	end)
end)

helpers.describe("what the manager says of a key set apart (keyboards-apart-manager)", function()
	helpers.it("answers for the tap of each binding, and retires it when the file changes", function()
		with_pad(GENERAL .. APART, function(_, s)
			helpers.assert_eq(s.manager.get_tap_action("caps_lock"), "copy")
			helpers.assert_eq(s.manager.get_tap_action(PAD .. "__CapsLock"), "paste")
			helpers.assert_eq(s.manager.get_tap_action("1234_5678__CapsLock"), nil)
			local guard = s.manager.capture_tap_action("tap_hold__" .. PAD .. "__CapsLock", "paste")
			helpers.assert_eq(guard and guard(), true)
			local fh = assert(io.open(s.tap_path, "ab")); fh:write("\n# edited\n"); fh:close()
			helpers.assert_eq(guard(), false)
		end)
	end)

	helpers.it("builds the engine it always built when no keyboard is set apart", function()
		with_pad(GENERAL, function(drive, s)
			helpers.assert_eq(s.engine.keyboards, false)
			helpers.assert_eq(s.engine.keyboard_of, nil)
			local _, actions = drive({ { CAPS, DOWN, 0, "b" }, { CAPS, UP, 60, "b" } })
			helpers.assert_eq(actions, "copy")
		end)
	end)
end)

helpers.describe("the file of a keyboard set apart (keyboards-apart-file)", function()
	helpers.it("is kept whole when another key is changed", function()
		with_pad(GENERAL .. APART .. '[keyboards.' .. PAD .. '.keys.KeyA]\ntap_action = "copy"\n'
			.. '[keyboards.' .. PAD .. '.chords]\nctrl_shift_KeyA = "cut"\n', function(_, s)
			helpers.assert_eq(Session.writer(s).set_tap("left_shift", "copy"), true)
			local fh = assert(io.open(s.tap_path, "rb")); local text = fh:read("*a"); fh:close()
			local kept = require("core.text.engine.toml_codec").decode(text).keyboards[PAD]
			helpers.assert_eq(kept, { name = "Pad", keys = { CapsLock = { tap_action = "paste", hold_modifier = "shift" },
				KeyA = { tap_action = "copy" } }, chords = { ctrl_shift_KeyA = "cut" } })
		end)
	end)
end)

require("tests.lua.keyboard.tap_hold_keyboards_contract").register(helpers)
