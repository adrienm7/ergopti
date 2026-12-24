--- tests/unit/keyboard/engine/generator/test_keyboards_apart.lua

--- ==============================================================================
--- MODULE: Keys Set Apart On One Keyboard In Generated Karabiner Rules
--- DESCRIPTION:
--- The same key does something else on the keyboard a `[keyboards]` table of
--- tap_hold.toml names. The generated rules are played through the pinned
--- Karabiner model, each key coming from a keyboard of its own.
--- ==============================================================================

local helpers = require("tests.helpers")
local Model = require("tests.support.karabiner_model")
local TOKEN = "0123456789abcdef0123456789abcdef"
local CAPS, SPACE, ESCAPE = "caps_lock", "spacebar", "escape"

local Generator
helpers.with_fresh_modules({ "keyboard.engine.runtime.generator", "core.fs.adapters.file_system", "core.logger.engine.logger" }, function()
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	Generator = helpers.load_with_stubs("keyboard.engine.runtime.generator")
end)
local FIELDS = require("keyboard.engine.runtime.defaults").tap_dance_fields

-- The keyboards the keys come from: any one, the pad set apart, the Mac's own.
local PAD_ID = "046d_c31c"
local DESK = { is_keyboard = true, vendor_id = 0x05ac, product_id = 0x0250 }
local PAD = { is_keyboard = true, vendor_id = 0x046d, product_id = 0xc31c }
local BUILT_IN = { is_keyboard = true, vendor_id = 0x05ac, product_id = 0x0342, is_built_in_keyboard = true }

local function action(id, key) return { id = id, label = id, karabiner_to = key and { { key_code = key } } or {} } end
local ACTIONS = { action("none"), action("copy", "1"), action("cut", "2"), action("paste", "3"), action("combo", "4"),
	action("shift", "left_shift"), action("ctrl", "left_control") }

local KEYS = {
	{ id = CAPS, label = CAPS, from = { key_code = CAPS, modifiers = { optional = { "any" } } } },
	{ id = SPACE, label = SPACE, from = { key_code = SPACE, modifiers = { optional = { "caps_lock" } } } },
	{ id = ESCAPE, label = ESCAPE, from = { key_code = ESCAPE, modifiers = { optional = { "caps_lock" } } } },
}
local COMBO = { id = "caps_escape", label = "caps + escape",
	from = { simultaneous = { { key_code = CAPS }, { key_code = ESCAPE } }, modifiers = { optional = { "any" } } } }

--- The rules of a configuration.
--- @param general table Key id -> binding on every keyboard.
--- @param keyboards table|nil Keyboard id -> { key id -> binding }.
--- @param extra table|nil Other state fields.
local function rules_of(general, keyboards, extra)
	local state = { tap_hold_config = general, keyboards_apart = keyboards, mod_combos_config = {},
		tap_hold_timeout_ms = 200, simultaneous_threshold_ms = 50, combo_symmetric = false, lone_modifier_tap_max_ms = 0 }
	for field, value in pairs(extra or {}) do state[field] = value end
	local built, err = Generator.build_karabiner_json(state, ACTIONS, KEYS, extra and extra.mod_combos_config and { COMBO } or {}, {},
		helpers.driver_root() .. "keyboard/data/", TOKEN)
	helpers.assert_nil(err)
	return built.profiles[1].complex_modifications.rules
end

local function engine_of(...)
	return Model.new(rules_of(...), { variables = { [Generator.mode_variable_name(TOKEN)] = 1 } })
end

--- Plays { at, "down"|"up", key, keyboard } and returns the digits and letters
--- an application reads, with their flags.
local function play(engine, events)
	local before, now = #engine:emissions(), events[1][1]
	for _, event in ipairs(events) do
		engine:advance(event[1] - now)
		now, engine.device = event[1], event[4]
		engine[event[2]](engine, event[3], event[2] == "up" or nil)
	end
	engine:advance(2000)
	local out = {}
	for index, event in ipairs(engine:emissions()) do
		if index > before and event.key_code and event.phase ~= "release" and event.key_code:match("^[%da-z]$") then
			local flags = {}
			for flag in pairs(event.flags) do flags[#flags + 1] = flag end
			table.sort(flags)
			out[#out + 1] = event.key_code .. (#flags > 0 and "+" .. table.concat(flags, "+") or "")
		end
	end
	return table.concat(out, " ")
end

local function tap(key, keyboard) return { { 0, "down", key, keyboard }, { 80, "up", key, keyboard } } end
local function chord(key, keyboard, other)
	return { { 0, "down", key, keyboard }, { 60, "down", "a", other or keyboard }, { 100, "up", "a", other or keyboard },
		{ 400, "up", key, keyboard } }
end

local GENERAL = { [CAPS] = { tap = "copy", hold = "ctrl" } }
local APART = { [PAD_ID] = { [CAPS] = { tap = "paste", hold = "shift" } } }

helpers.describe("a key set apart on one keyboard (keyboards-apart)", function()
	helpers.it("taps and holds its own there, the general one elsewhere", function()
		helpers.assert_eq(play(engine_of(GENERAL, APART), tap(CAPS, DESK)), "1")
		helpers.assert_eq(play(engine_of(GENERAL, APART), tap(CAPS, PAD)), "3")
		helpers.assert_eq(play(engine_of(GENERAL, APART), chord(CAPS, DESK)), "a+left_control")
		helpers.assert_eq(play(engine_of(GENERAL, APART), chord(CAPS, PAD)), "a+left_shift")
	end)

	helpers.it("a hold on one keyboard acts on a key struck on the other", function()
		helpers.assert_eq(play(engine_of(GENERAL, APART), chord(CAPS, PAD, DESK)), "a+left_shift")
	end)

	helpers.it("replaces the whole key, and an empty entry gives it back", function()
		local only_tap = { [PAD_ID] = { [CAPS] = { tap = "paste", hold = "none" } } }
		helpers.assert_eq(play(engine_of(GENERAL, only_tap), chord(CAPS, PAD)), "3 a", "no Ctrl from the general hold")
		local native = { [PAD_ID] = { [CAPS] = { tap = "none", hold = "none" } } }
		local engine = engine_of(GENERAL, native)
		helpers.assert_eq(play(engine, tap(CAPS, PAD)), "", "no copy")
		local typed = false
		for _, event in ipairs(engine:emissions()) do typed = typed or event.key_code == CAPS end
		helpers.assert_true(typed, "Caps Lock is itself on that keyboard")
	end)

	helpers.it("names the built-in keyboard, whatever its model", function()
		local engine = function() return engine_of(GENERAL, { built_in = { [CAPS] = { tap = "paste", hold = "none" } } }) end
		helpers.assert_eq(play(engine(), tap(CAPS, BUILT_IN)), "3")
		helpers.assert_eq(play(engine(), tap(CAPS, PAD)), "1")
	end)

end)

helpers.describe("the taps and combinations of a key set apart (keyboards-apart-rules)", function()
	helpers.it("counts the taps of each keyboard apart, whichever has a dance", function()
		local dance = { tap = "copy", hold = "ctrl", [FIELDS.taps[2]] = "cut", [FIELDS.holds[2]] = "ctrl" }
		local twice = function(first, second)
			return { { 0, "down", CAPS, first }, { 60, "up", CAPS, first }, { 120, "down", CAPS, second }, { 180, "up", CAPS, second } }
		end
		local plain = { [PAD_ID] = { [CAPS] = { tap = "paste", hold = "shift" } } }
		helpers.assert_eq(play(engine_of({ [CAPS] = dance }, plain), twice(PAD, PAD)), "3 3", "the pad has no dance")
		helpers.assert_eq(play(engine_of({ [CAPS] = dance }, plain), twice(DESK, DESK)), "1 2")
		helpers.assert_eq(play(engine_of(GENERAL, { [PAD_ID] = { [CAPS] = dance } }), twice(PAD, PAD)), "1 2")
		helpers.assert_eq(play(engine_of(GENERAL, { [PAD_ID] = { [CAPS] = dance } }), twice(DESK, DESK)), "1 1")
	end)

	helpers.it("runs the tap a dance keeps waiting before the same key types on the other keyboard", function()
		-- A copy would run at its release already: it leaves no trace a second tap has to undo.
		local dance = { tap = "combo", hold = "ctrl", [FIELDS.taps[2]] = "cut" }
		local crossed = function(first, second)
			return { { 0, "down", CAPS, first }, { 60, "up", CAPS, first }, { 120, "down", CAPS, second }, { 180, "up", CAPS, second } }
		end
		local typed = { [PAD_ID] = { [CAPS] = { tap = "paste", hold = "none" } } }
		helpers.assert_eq(play(engine_of({ [CAPS] = dance }, typed), crossed(DESK, PAD)), "4 3")
		helpers.assert_eq(play(engine_of({ [CAPS] = { tap = "paste", hold = "none" } }, { [PAD_ID] = { [CAPS] = dance } }),
			crossed(PAD, DESK)), "4 3")
		local other = { tap = "paste", hold = "ctrl", [FIELDS.taps[2]] = "copy" }
		local both = { [PAD_ID] = { [CAPS] = other } }
		helpers.assert_eq(play(engine_of({ [CAPS] = dance }, both), crossed(DESK, PAD)), "4 3", "two dances, one tap each")
		helpers.assert_eq(play(engine_of({ [CAPS] = dance }, both), crossed(PAD, DESK)), "3 4")
	end)

	helpers.it("a combination fires on both keyboards, whatever its first key holds there", function()
		local with_combo = { mod_combos_config = { caps_escape = { tap = "combo", hold = "none", combo = "none" } } }
		for name, keyboard in pairs({ desk = DESK, pad = PAD }) do
			helpers.assert_eq(play(engine_of(GENERAL, APART, with_combo), { { 0, "down", CAPS, keyboard }, { 100, "down", ESCAPE, keyboard },
				{ 160, "up", ESCAPE, keyboard }, { 220, "up", CAPS, keyboard } }), "4", name)
		end
	end)

end)

helpers.describe("the rules a keyboard set apart adds (keyboards-apart-graph)", function()
	helpers.it("follows the Tap-Holds switch", function()
		helpers.assert_eq(play(engine_of(GENERAL, APART, { tap_holds_enabled = false }), tap(CAPS, PAD)), "")
		for _, rule in ipairs(rules_of(GENERAL, APART, { tap_holds_enabled = false })) do
			for _, manipulator in ipairs(rule.manipulators) do
				for _, condition in ipairs(manipulator.conditions) do
					helpers.assert_true(condition.type ~= "device_if" and condition.type ~= "device_unless", rule.description)
				end
			end
		end
	end)

	helpers.it("adds nothing when no keyboard is set apart", function()
		helpers.assert_eq(rules_of(GENERAL, nil), rules_of(GENERAL, {}))
		for _, rule in ipairs(rules_of(GENERAL, nil)) do
			for _, manipulator in ipairs(rule.manipulators) do
				for _, condition in ipairs(manipulator.conditions) do
					helpers.assert_true(not condition.type:match("^device"), rule.description)
				end
			end
		end
	end)
end)
