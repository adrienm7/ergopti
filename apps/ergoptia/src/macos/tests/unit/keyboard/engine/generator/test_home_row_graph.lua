--- tests/unit/keyboard/engine/generator/test_home_row_graph.lua

--- ==============================================================================
--- MODULE: Home Row Modifiers Among The Generated Karabiner Rules
--- DESCRIPTION:
--- The `[home_row]` table of a tap_hold.toml, read by the real reader, and the
--- whole rule graph the generator writes for it, played through the pinned
--- Karabiner model. test_home_row_rules.lua pins what the home row decides; this
--- file pins how it lives with the tap-holds, the keyboards set apart and the
--- switches, and that nothing changes while it is off.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.engine.tap_hold_file_fixture")
local Json = require("core.text.engine.json")
local Player = require("tests.support.keyboard.engine.keyboards_player")
local DESK = { is_keyboard = true, vendor_id = 0x05ac, product_id = 0x0250 }
local PAD = { is_keyboard = true, vendor_id = 0x046d, product_id = 0xc31c }

local function key(code) return { { key_code = code } } end
local function action(id, events) return { id = id, label = id, karabiner_to = events } end
local ACTIONS = { action("none", {}), action("copy", { { key_code = "c", modifiers = { "left_command" } } }),
	action("return", key("return_or_enter")), action("ctrl", key("left_control")), action("shift", key("left_shift")) }
local ON = "[home_row]\nenabled = true\n"

--- The rules of a tap_hold.toml, with the general keys of the shared default off.
local function rules_of(text, change)
	local rules
	Fixture.with_folder(function(f)
		Fixture.write(f.path, "[tap_hold]\ninherit_defaults = false\n" .. text)
		local state = f.load()
		state.tap_holds_enabled, state.lone_modifier_tap_max_ms, state.mod_combos_config = true, 500, {}
		if change then change(state) end
		local built, err = Player.Generator.build_karabiner_json(state, ACTIONS, f.keys, {}, {},
			helpers.driver_root() .. "keyboard/data/", Player.TOKEN)
		helpers.assert_nil(err)
		rules = built.profiles[1].complex_modifications.rules
	end)
	return rules
end

--- Plays { ms, "down"|"up", key code, keyboard } events, long after the last ones.
local function play(text, events, change)
	local late = {}
	for index, event in ipairs(events) do
		late[index] = { event[1] + 10000, event[2], event[3], event[4] or DESK }
	end
	local engine = Player.engine(rules_of(text, change))
	-- The clock starts long after anything was typed.
	engine:advance(100000)
	return Player.play(engine, late)
end

local function nested(outer, inner)
	return { { 0, "down", outer }, { 40, "down", inner }, { 90, "up", inner }, { 120, "up", outer } }
end
local function rolled(first, second)
	return { { 0, "down", first }, { 60, "down", second }, { 90, "up", first }, { 130, "up", second } }
end

helpers.describe("home row modifiers in the generated rules (home-row-graph)", function()
	helpers.it("puts Cmd under the finger Ctrl has elsewhere", function()
		helpers.assert_eq(play(ON, nested("d", "u")), "u+left_command")
		helpers.assert_eq(play(ON, nested("a", "u")), "u+left_control")
		helpers.assert_eq(play(ON, rolled("d", "u")), "d u")
	end)

	helpers.it("changes nothing while it is off", function()
		local off = "[home_row]\nenabled = false\nhold_ms = 400\n"
		helpers.assert_eq(Json.encode(rules_of(off)), Json.encode(rules_of("")), "the same graph, byte for byte")
		helpers.assert_eq(Json.encode(rules_of(ON, function(state) state.tap_holds_enabled = false end)),
			Json.encode(rules_of("", function(state) state.tap_holds_enabled = false end)), "with the Tap-Holds off too")
	end)

	helpers.it("stays off a keyboard that sets the letter apart", function()
		local text = ON .. '[keyboards.046d_c31c.keys.KeyD]\ntap_action = "copy"\n'
		helpers.assert_eq(play(text, { { 0, "down", "d", PAD }, { 60, "up", "d", PAD } }), "c+left_command")
		helpers.assert_eq(play(text, nested("d", "u")), "u+left_command")
	end)

	helpers.it("keeps the tap-hold keys struck between words", function()
		-- Enter is a typing key with a hold; the player shows letters, digits and Enter.
		local text = ON .. '[tap_hold.keys.enter]\nhold_modifier = "shift"\n'
		helpers.assert_eq(play(text, { { 0, "down", "return_or_enter" }, { 60, "up", "return_or_enter" } }), "return_or_enter")
		helpers.assert_eq(play(text, { { 0, "down", "return_or_enter" }, { 60, "up", "return_or_enter" }, { 120, "down", "d" },
			{ 180, "down", "u" }, { 210, "up", "u" }, { 240, "up", "d" } }), "return_or_enter d u", "a letter soon after Enter is typing")
		helpers.assert_eq(play(text, rolled("d", "return_or_enter")), "d return_or_enter")
	end)

	helpers.it("holds a real modifier for what comes past the delay", function()
		local function twice(letter, digit)
			return { { 0, "down", letter }, { 400, "down", digit }, { 440, "up", digit }, { 500, "down", digit },
				{ 540, "up", digit }, { 600, "up", letter } }
		end
		helpers.assert_eq(play(ON, twice("k", "5")), "5+left_command 5+left_command")
		helpers.assert_eq(play(ON, twice("d", "5")), "d 5 5", "5 is under the hand that holds")
	end)

	helpers.it("deploys a graph of a bounded size", function()
		local without, with = #Json.encode(rules_of("")), #Json.encode(rules_of(ON .. "layer_one_shots = true\n"))
		helpers.assert_true(with - without < 3000000, "the home row adds " .. (with - without) .. " bytes")
	end)
end)
