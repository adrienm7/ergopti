--- tests/unit/keyboard/engine/generator/test_keyboards_apart_every_key.lua

--- ==============================================================================
--- MODULE: Any Key Set Apart On One Keyboard, In Generated Karabiner Rules
--- DESCRIPTION:
--- A small second keyboard serves as a shortcut pad: a `[keyboards]` table of
--- tap_hold.toml is read by the real reader, and the rules generated for it are
--- played through the pinned Karabiner model with the shipped actions.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.tap_hold_file_fixture")
local DESK = { is_keyboard = true, vendor_id = 0x05ac, product_id = 0x0250 }
local PAD = { is_keyboard = true, vendor_id = 0x046d, product_id = 0xc31c }

local Player = require("tests.support.keyboard.engine.keyboards_player")
local Generator, play, TOKEN = Player.Generator, Player.play, Player.TOKEN

local function key(code) return { { key_code = code } } end
local function command(code) return { { key_code = code, modifiers = { "left_command" } } } end
local function action(id, events) return { id = id, label = id, karabiner_to = events } end
local ACTIONS = { action("none", {}), action("copy", command("c")), action("cut", command("x")), action("paste", command("v")),
	action("return", key("return_or_enter")), action("backspace", key("delete_or_backspace")), action("ctrl", key("left_control")) }

--- The table of a key of the pad, and of its chords.
local function own(code, fields) return "[keyboards.046d_c31c.keys." .. code .. "]\n" .. fields .. "\n" end
local function chords(lines) return "[keyboards.046d_c31c.chords]\n" .. lines .. "\n" end

--- The rules of a tap_hold.toml, with the general keys of the shared default off.
local function rules_of(text)
	local rules
	Fixture.with_folder(function(f)
		Fixture.write(f.path, "[tap_hold]\ninherit_defaults = false\n" .. text)
		local state = f.load()
		state.tap_holds_enabled, state.lone_modifier_tap_max_ms, state.mod_combos_config = true, 0, {}
		local built, err = Generator.build_karabiner_json(state, ACTIONS, f.keys, {}, {}, helpers.driver_root() .. "keyboard/data/", TOKEN)
		helpers.assert_nil(err)
		rules = built.profiles[1].complex_modifications.rules
	end)
	return rules
end

local function engine_of(text)
	return Player.engine(rules_of(text))
end

local function tap(code, keyboard) return { { 0, "down", code, keyboard }, { 60, "up", code, keyboard } } end
local function under(modifier, code, keyboard, holder)
	return { { 0, "down", modifier, holder or keyboard }, { 40, "down", code, keyboard }, { 80, "up", code, keyboard },
		{ 120, "up", modifier, holder or keyboard } }
end

helpers.describe("any key set apart on one keyboard (keyboards-apart-every-key)", function()
	helpers.it("a letter runs its action there and types itself elsewhere", function()
		local text = own("KeyA", 'tap_action = "copy"')
		helpers.assert_eq(play(engine_of(text), tap("a", PAD)), "c+left_command")
		helpers.assert_eq(play(engine_of(text), tap("a", DESK)), "a")
		helpers.assert_eq(play(engine_of(text), tap("b", PAD)), "b")
	end)

	helpers.it("is itself while a modifier is held, whichever keyboard holds it", function()
		local text = own("KeyA", 'tap_action = "copy"')
		for _, modifier in ipairs({ "left_command", "right_control", "left_shift", "right_option" }) do
			helpers.assert_eq(play(engine_of(text), under(modifier, "a", PAD)), "a+" .. modifier)
			helpers.assert_eq(play(engine_of(text), under(modifier, "a", PAD, DESK)), "a+" .. modifier)
		end
	end)

	helpers.it("a letter with a hold still types, and holds once kept down", function()
		local text = own("KeyA", 'hold_modifier = "ctrl"')
		helpers.assert_eq(play(engine_of(text), tap("a", PAD)), "a")
		helpers.assert_eq(play(engine_of(text), { { 0, "down", "a", PAD }, { 400, "down", "b", DESK }, { 440, "up", "b", DESK },
			{ 500, "up", "a", PAD } }), "b+left_control")
		helpers.assert_eq(play(engine_of(text), { { 0, "down", "a", PAD }, { 60, "down", "b", PAD }, { 90, "up", "a", PAD },
			{ 130, "up", "b", PAD } }), "a b", "rolled over another letter, both are typed in order")
	end)

	helpers.it("counts the taps of a letter", function()
		local text = own("KeyA", 'tap_action = "paste"\ntap_action_2 = "cut"')
		helpers.assert_eq(play(engine_of(text), { { 0, "down", "a", PAD }, { 40, "up", "a", PAD }, { 90, "down", "a", PAD },
			{ 130, "up", "a", PAD } }), "x+left_command")
		helpers.assert_eq(play(engine_of(text), tap("a", PAD)), "v+left_command")
	end)
end)

helpers.describe("a chord set apart on one keyboard (keyboards-apart-chords)", function()
	helpers.it("runs there without its modifiers, and stays itself elsewhere", function()
		local text = chords('ctrl_KeyA = "enter"')
		helpers.assert_eq(play(engine_of(text), under("left_control", "a", PAD)), "return_or_enter")
		helpers.assert_eq(play(engine_of(text), under("right_control", "a", PAD, DESK)), "return_or_enter")
		helpers.assert_eq(play(engine_of(text), under("left_control", "a", DESK)), "a+left_control")
		helpers.assert_eq(play(engine_of(text), tap("a", PAD)), "a")
		helpers.assert_eq(play(engine_of(text), under("left_shift", "a", PAD)), "a+left_shift", "another modifier is another chord")
	end)

	helpers.it("stands beside the key's own setting", function()
		local text = own("KeyA", 'tap_action = "paste"') .. chords('ctrl_KeyA = "copy"')
		helpers.assert_eq(play(engine_of(text), tap("a", PAD)), "v+left_command")
		helpers.assert_eq(play(engine_of(text), under("left_control", "a", PAD)), "c+left_command")
	end)

	helpers.it("runs on a tap-hold key, a dance of it included", function()
		for _, second in ipairs({ "", 'tap_action_2 = "cut"\n' }) do
			local text = '[tap_hold.keys.caps_lock]\ntap_action = "paste"\n' .. second .. chords('ctrl_CapsLock = "copy"')
			helpers.assert_eq(play(engine_of(text), under("left_control", "caps_lock", PAD)), "c+left_command")
		end
	end)
end)

helpers.describe("the rules of a key set apart (keyboards-apart-graph)", function()
	--- The manipulators of the pad whose `from` names a key.
	local function manipulators_of(text, field, name)
		local found = {}
		for _, rule in ipairs(rules_of(text)) do
			for _, manipulator in ipairs(rule.manipulators) do
				for _, condition in ipairs(manipulator.conditions or {}) do
					if condition.type == "device_if" and manipulator.from[field] == name then found[#found + 1] = manipulator end
				end
			end
		end
		return found
	end
	local function last_event(manipulator) return manipulator.to[#manipulator.to] end

	helpers.it("runs an action once a press and repeats a tap that is a key", function()
		helpers.assert_eq(last_event(manipulators_of(own("KeyA", 'tap_action = "copy"'), "key_code", "a")[1])["repeat"], false)
		helpers.assert_eq(last_event(manipulators_of(chords('ctrl_KeyA = "copy"'), "key_code", "a")[1])["repeat"], false)
		helpers.assert_nil(last_event(manipulators_of(own("KeyA", 'tap_action = "backspace"'), "key_code", "a")[1])["repeat"])
	end)

	helpers.it("takes a media key, which gives itself back on a hold's tap", function()
		local held = manipulators_of(own("MediaPlayPause", 'hold_modifier = "ctrl"'), "consumer_key_code", "play_or_pause")
		helpers.assert_eq(#held, 1)
		helpers.assert_eq(held[1].to_if_alone, { { consumer_key_code = "play_or_pause" } })
		helpers.assert_nil(held[1].from.key_code)
		helpers.assert_eq(#manipulators_of(own("F13", 'tap_action = "copy"'), "key_code", "f13"), 1)
	end)

	helpers.it("takes a key with no name by the number Karabiner calls it (keyboards-apart-usage)", function()
		local media = manipulators_of(own("usage_000c_0184", 'tap_action = "copy"'), "consumer_key_code", 0x184)
		helpers.assert_eq(#media, 1)
		helpers.assert_eq(math.type(media[1].from.consumer_key_code), "integer", "written as a number, without a fraction")
		helpers.assert_eq(last_event(media[1]).key_code, "c")
		helpers.assert_eq(#manipulators_of(own("usage_0007_00a5", 'tap_action = "copy"'), "key_code", 0xa5), 1)
		helpers.assert_eq(#manipulators_of(chords('ctrl_usage_000c_0184 = "copy"'), "consumer_key_code", 0x184), 1)
		helpers.assert_eq(#manipulators_of(own("usage_ff00_0001", 'tap_action = "copy"'), "key_code", 1), 0, "a page Karabiner takes no number of")
		helpers.assert_eq(#manipulators_of(own("usage_0007_00e0", 'tap_action = "copy"'), "key_code", 0xe0), 0, "a modifier key keeps its name")
	end)
end)
