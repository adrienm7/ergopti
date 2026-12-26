--- tests/unit/keyboard/engine/layers/test_nav_layer_events.lua

--- ==============================================================================
--- MODULE: Navigation Layer Rule Events (macOS)
--- DESCRIPTION:
--- The exact Karabiner rule one binding becomes, on a small hand-written key
--- registry: which key it takes, what it sends, on which conditions, and how
--- the rule is described in Karabiner's own window. A binding Karabiner cannot
--- hold refuses the rule and names the key, modifier or handler at fault.
---
--- COVERAGE:
--- 1. Every modifier, the ISO override, the consumer and mouse events, and the
---    product's name for the ISO pair.
--- 2. The Fn variants of the function keys, and the variants of a repeat count.
--- 3. The description of each kind of resolution.
--- 4. Malformed inputs, each with its message, reported where the caller is.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Recorded = require("tests.support.keyboard.recorded_module")

local THIS_FILE = "test_nav_layer_events"
local FKEYS = "system.use_fkeys_as_standard_function_keys"





-- ====================================
-- ====================================
-- ======= 1/ Doubles and setup =======
-- ====================================
-- ====================================

--- A registry holding one key of each shape the rule reads.
local function registry()
	local function key(karabiner, extra)
		local entry = { kind = "key", karabiner = karabiner }
		for name, value in pairs(extra or {}) do entry[name] = value end
		return entry
	end
	return { keys = {
		KeyA = key({ key_code = "a" }), KeyB = key({ key_code = "b" }), KeyC = key({ key_code = "c" }),
		F1 = key({ key_code = "f1" }, { group = "function" }), F12 = key({ key_code = "f12" }, { group = "function" }),
		Escape = key({ key_code = "escape" }, { group = "function" }), F2 = key({ key_code = "f2" }),
		Volume = key({ consumer_key_code = "volume_increment" }),
		Back = { kind = "mouse_button", karabiner = { pointing_button = "button4" } },
		Wheel = { kind = "wheel", axis = "vertical", direction = 1 },
		Section = key({ key_code = "non_us_backslash" }, { macos_iso = { karabiner = { key_code = "grave_accent_and_tilde" } } }),
		Backquote = key({ key_code = "grave_accent_and_tilde" }, { macos_iso = { karabiner = "absent" } }),
		ShiftLeft = key({ key_code = "left_shift" }), AltLeft = key({ key_code = "left_option" }),
		Nothing = key("null"), Numeric = key({ key_code = 5 }),
	} }
end

--- A keystroke resolution from "mod+mod+Key" chords.
local function keystroke(...)
	local chords = {}
	for index, text in ipairs({ ... }) do
		local mods = {}
		for mod in text:gmatch("([^+]+)%+") do mods[#mods + 1] = mod end
		chords[index] = { mods = mods, key = text:match("[^+]+$") }
	end
	return { kind = "keystroke", chords = chords }
end

--- Runs a scenario with the module and `build(bindings, product)`.
local function with_layer(scenario)
	Recorded.with("keyboard.engine.layers.nav_layer", {}, function(layer)
		scenario(function(bindings, product, keys)
			return layer.build_rule(bindings, keys or registry(), product or "ansi")
		end, layer)
	end)
end

--- The manipulator every binding shares, to compare whole.
local function manipulator(from, label, to, ...)
	from.modifiers = { optional = { "any" } }
	return { type = "basic", from = from, description = "Navigation layer: " .. label, to = to,
		conditions = { { type = "variable_if", name = "layer_active", value = 1 }, ... } }
end





-- =============================
-- =============================
-- ======= 2/ Keystrokes =======
-- =============================
-- =============================

helpers.describe("Navigation layer keystroke events", function()
	helpers.it("sends each chord with its modifiers, on any physical key", function()
		with_layer(function(build)
			local cases = {
				{ "KeyA", keystroke("KeyB"), { key_code = "a" }, "KeyA — KeyB", { { key_code = "b" } } },
				{ "KeyA", keystroke("ctrl+alt+shift+meta+fn+KeyB"), { key_code = "a" }, "KeyA — ctrl+alt+shift+meta+fn+KeyB",
					{ { key_code = "b", modifiers = { "control", "option", "shift", "command", "fn" } } } },
				{ "Back", keystroke("meta+KeyB", "Volume"), { pointing_button = "button4" }, "Back — meta+KeyB, Volume",
					{ { key_code = "b", modifiers = { "command" } }, { consumer_key_code = "volume_increment" } } },
				{ "Volume", keystroke("Back"), { consumer_key_code = "volume_increment" }, "Volume — Back",
					{ { pointing_button = "button4" } } },
				-- F2 is no function key in this registry, and Escape is no F-number.
				{ "KeyA", keystroke("F2", "Escape"), { key_code = "a" }, "KeyA — F2, Escape",
					{ { key_code = "f2" }, { key_code = "escape" } } },
			}
			for _, case in ipairs(cases) do
				local rule = build({ [case[1]] = case[2] })
				helpers.assert_eq(rule, {
					description = "Navigation layer — generated from layers.toml, active while layer_active == 1",
					manipulators = { manipulator(case[3], case[4], case[5]) },
				}, case[4])
			end
		end)
	end)

	helpers.it("takes the ISO name of a key, and sends the name the product expects", function()
		with_layer(function(build)
			for product, sent in pairs({ ansi = "grave_accent_and_tilde", iso = "non_us_backslash" }) do
				local rule = build({ Section = keystroke("Section") }, product)
				helpers.assert_eq(rule.manipulators[1].from.key_code, "grave_accent_and_tilde", "an input is the device's")
				helpers.assert_eq(rule.manipulators[1].to[1].key_code, sent, product)
			end
			helpers.assert_eq(build({ Backquote = { kind = "none" } }).manipulators[1].from.key_code,
				"grave_accent_and_tilde", "an override without an event is ignored")
		end)
	end)

	helpers.it("sends a function key in either top-row mode, with Fn added once", function()
		with_layer(function(build)
			local media = { type = "variable_unless", name = FKEYS, value = true }
			local standard = { type = "variable_if", name = FKEYS, value = true }
			local media_label = " (Fn added: the top row is media keys)"
			local standard_label = " (the top row is standard function keys)"
			local function check(chord, label, with_fn, plain)
				helpers.assert_eq(build({ KeyA = chord }).manipulators, {
					manipulator({ key_code = "a" }, "KeyA — " .. label .. media_label, with_fn, media),
					manipulator({ key_code = "a" }, "KeyA — " .. label .. standard_label, plain, standard),
				}, label)
			end
			check(keystroke("F1"), "F1", { { key_code = "f1", modifiers = { "fn" } } }, { { key_code = "f1" } })
			check(keystroke("KeyB", "ctrl+F12"), "KeyB, ctrl+F12",
				{ { key_code = "b" }, { key_code = "f12", modifiers = { "control", "fn" } } },
				{ { key_code = "b" }, { key_code = "f12", modifiers = { "control" } } })
			check(keystroke("fn+F1"), "fn+F1", { { key_code = "f1", modifiers = { "fn" } } },
				{ { key_code = "f1", modifiers = { "fn" } } })
		end)
	end)

	helpers.it("lists the keys in order, leaves the wheel out, and has no empty rule", function()
		with_layer(function(build)
			local none = { kind = "none" }
			local rule = build({ KeyC = none, Wheel = keystroke("KeyA"), KeyA = none, KeyB = none, Back = none })
			local order = {}
			for index, one in ipairs(rule.manipulators) do
				order[index] = one.from.key_code or one.from.pointing_button
				helpers.assert_eq(one.to, { { key_code = "vk_none" } })
			end
			helpers.assert_eq(order, { "button4", "a", "b", "c" })
			helpers.assert_nil(build({ Wheel = keystroke("KeyA") }), "a wheel is Hammerspoon's to run")
			helpers.assert_nil(build({}))
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 3/ Counts and handlers =======
-- ======================================
-- ======================================

helpers.describe("Navigation layer counts and handlers", function()
	local reset = { set_variable = { name = "nav_repeat_count", value = 1 } }
	local function count(value) return { kind = "repeat_count", count = value } end
	local function when(value) return { type = "variable_if", name = "nav_repeat_count", value = value } end

	helpers.it("repeats the last chord of a repeatable action for each count, once per count", function()
		with_layer(function(build)
			local action = keystroke("ctrl+KeyA", "KeyB")
			action.repeatable, action.action = true, "select_word"
			local rule = build({ KeyA = count(3), KeyB = count(2), Back = count(3), Escape = count(1), KeyC = action })
			local ctrl_a, b = { key_code = "a", modifiers = { "control" } }, { key_code = "b" }
			local from = function() return { key_code = "c" } end
			helpers.assert_eq({ rule.manipulators[5], rule.manipulators[6], rule.manipulators[7] }, {
				manipulator(from(), "KeyC — select_word (×2)", { ctrl_a, b, b, reset }, when(2)),
				manipulator(from(), "KeyC — select_word (×3)", { ctrl_a, b, b, b, reset }, when(3)),
				manipulator(from(), "KeyC — select_word", { ctrl_a, b, reset }),
			})
			helpers.assert_eq(rule.manipulators[1], manipulator({ pointing_button = "button4" }, "Back — repeat_count:3",
				{ { set_variable = { name = "nav_repeat_count", value = 3 } } }))
			helpers.assert_eq(#rule.manipulators, 7, "two keys setting one count share its variant")
		end)
	end)

	helpers.it("resets the count after a plain key only where the layer sets one", function()
		with_layer(function(build)
			local action = keystroke("KeyB")
			action.repeatable = true
			-- A count of one is the resting value: no variant, but the layer counts.
			local rule = build({ KeyA = count(1), KeyB = keystroke("KeyC"), KeyC = action })
			helpers.assert_eq(rule.manipulators[2].to, { { key_code = "c" }, reset })
			helpers.assert_eq(rule.manipulators[3].to, { { key_code = "b" }, reset })
			helpers.assert_eq(#rule.manipulators, 3)
			helpers.assert_eq(build({ KeyC = action }).manipulators[1].to, { { key_code = "b" } })
		end)
	end)

	helpers.it("knows a layer that sets a count", function()
		with_layer(function(_, layer)
			helpers.assert_eq(layer.binds_repeat_count({ KeyA = keystroke("KeyB"), KeyB = count(2) }), true)
			for _, bindings in ipairs({ { KeyA = keystroke("KeyB") }, { KeyA = "repeat_count" }, {} }) do
				helpers.assert_eq(layer.binds_repeat_count(bindings), false)
			end
			helpers.assert_eq(layer.binds_repeat_count(nil), false)
			helpers.assert_eq({ layer.REPEAT_COUNT_VAR_NAME, layer.REPEAT_COUNT_RESET_VALUE, layer.KEYBOARD_FORM },
				{ "nav_repeat_count", 1, "iso" })
		end)
	end)

	helpers.it("runs the driver's own handlers", function()
		with_layer(function(build)
			local function call(handler) return build({ KeyA = { kind = "call", handler = handler, action = handler } }) end
			for handler, consumer in pairs({ brightness_up = "display_brightness_increment",
				brightness_down = "display_brightness_decrement" }) do
				helpers.assert_eq(call(handler).manipulators, { manipulator({ key_code = "a" }, "KeyA — " .. handler,
					{ { consumer_key_code = consumer } }) })
			end
			local expected = manipulator({ key_code = "a" }, "KeyA — tap_escape_hold_option_shift",
				{ { key_code = "left_shift", modifiers = { "left_option" } } })
			expected.to_if_alone = { { key_code = "escape" } }
			helpers.assert_eq(call("tap_escape_hold_option_shift").manipulators, { expected })
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 4/ Refusals =======
-- ===========================
-- ===========================

--- The message a call raises.
local function raised(call)
	local ok, err = pcall(call)
	helpers.assert_eq(ok, false, "the call must be refused")
	return tostring(err)
end

helpers.describe("Navigation layer rule refusals", function()
	helpers.it("names the key, modifier, handler or kind Karabiner cannot take", function()
		with_layer(function(build)
			local none = { kind = "none" }
			local cases = {
				{ { Ghost = none }, "nav_layer: Ghost is not in the physical-key registry" },
				{ { Nothing = none }, "nav_layer: Karabiner cannot take or send Nothing" },
				{ { Numeric = none }, "nav_layer: Karabiner cannot take or send Numeric" },
				{ { KeyA = keystroke("Wheel") }, "nav_layer: Karabiner cannot take or send Wheel" },
				{ { KeyA = keystroke("Ghost") }, "nav_layer: Ghost is not in the physical-key registry" },
				{ { KeyA = keystroke("hyper+KeyB") }, "nav_layer: Karabiner cannot send the hyper modifier" },
				{ { KeyA = { kind = "call", handler = "nobody" } }, "nav_layer: no macOS handler implements call:nobody" },
				{ { KeyA = { kind = "macro" } }, "nav_layer: Karabiner has no macro resolution" },
			}
			for _, case in ipairs(cases) do
				helpers.assert_contains(raised(function() build(case[1]) end), case[2])
			end
		end)
	end)

	helpers.it("refuses inputs that are no layer, and blames its caller", function()
		with_layer(function(_, layer)
			local inputs = "nav_layer.build_rule needs the bindings and the physical-key registry"
			local product = "nav_layer.build_rule needs the virtual keyboard product, ansi or iso, got "
			local cases = {
				{ {}, nil, "ansi", inputs }, { nil, registry(), "ansi", inputs }, { {}, {}, "ansi", inputs },
				{ {}, { keys = "KeyA" }, "ansi", inputs }, { {}, registry(), nil, product .. "nil" },
				{ {}, registry(), "jis", product .. "jis" },
			}
			for index = 1, 6 do
				local case = cases[index]
				local message = raised(function()
					local rule = layer.build_rule(case[1], case[2], case[3])
					return rule
				end)
				helpers.assert_contains(message, case[4])
				helpers.assert_contains(message, THIS_FILE, "the message points at the caller")
			end
			local function refusal(resolution)
				return raised(function()
					local rule = layer.build_rule({ KeyA = resolution }, registry(), "ansi")
					return rule
				end)
			end
			helpers.assert_contains(refusal({ kind = "call", handler = "nobody" }), THIS_FILE)
			helpers.assert_contains(refusal({ kind = "macro" }), THIS_FILE)
			helpers.assert_contains(refusal(keystroke("hyper+KeyB")), "nav_layer.lua:", "a chord is the layer's own fault")
		end)
	end)

	helpers.it("blames the caller of a handler run on a registry without its keys", function()
		with_layer(function(_, layer)
			for _, entry in ipairs({ false, { karabiner = "null" } }) do
				local message = raised(function()
					layer.CALL_HANDLERS.tap_escape_hold_option_shift({}, { keys = { ShiftLeft = entry or nil } })
				end)
				helpers.assert_contains(message, "ShiftLeft")
				helpers.assert_contains(message, THIS_FILE)
			end
		end)
	end)
end)
