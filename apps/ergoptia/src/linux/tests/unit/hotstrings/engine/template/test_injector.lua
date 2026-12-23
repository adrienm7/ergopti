--- tests/unit/hotstrings/engine/template/test_injector.lua

--- ==============================================================================
--- MODULE: Hotstring Template Transaction (Linux injector)
--- DESCRIPTION:
--- Reads the evdev events `injector.inject_template` writes for each kind of
--- atom of a template segment: the erase, the text, a chord (modifiers down,
--- key, modifiers up), the Left steps of a cursor and the replayed terminator,
--- all through one output transaction, plus the chord resolver every key
--- operation goes through.
--- ==============================================================================

local restore_loaded = require("tests.helpers").keep_loaded({ "platform.input.keyboard_hook" })
local helpers = require("tests.helpers")
local EvdevCodes = require("platform.input.evdev_codes")

--- Loads the injector over a recording channel and a layout that types `chars`.
--- @param chars string The characters the fake layout can type.
--- @return table injector
--- @return table events `code:value` strings, in order.
--- @return table code_of Evdev code of each typable character.
local function with_recorder(chars)
	local layout_table, code_of, code = {}, {}, 200
	for index = 1, #chars do
		local char = chars:sub(index, index)
		layout_table[char] = { keycode = code, level = 1, mods = {} }
		code_of[char] = code
		code = code + 1
	end
	local layout = helpers.load_module("layouts.adapters.keyboard_layout")
	layout._set_table_for_test(layout_table)
	package.loaded["layouts.adapters.keyboard_layout"] = layout
	package.loaded["platform.input.keyboard_hook"] = {
		held_text_modifier_codes = function() return {} end,
	}
	local injector = helpers.load_module("hotstrings.engine.injector")
	local events = {}
	injector._set_uinput({
		is_open = function() return true end,
		emit = function(key, value)
			events[#events + 1] = key .. ":" .. value
			return true
		end,
	})
	return injector, events, code_of
end

--- @param codes table Keycodes, pressed in order.
--- @return table Expected down and up pairs.
local function presses(codes)
	local out = {}
	for _, code in ipairs(codes) do
		out[#out + 1] = code .. ":1"
		out[#out + 1] = code .. ":0"
	end
	return out
end

helpers.describe("template transaction (hotstring-templates)", function()
	helpers.it("erases, types, presses a chord and steps the cursor back in one transaction (hotstring-templates)", function()
		local injector, events, code_of = with_recorder("ab ")
		local chord = { mods = { EvdevCodes.KEY_LEFTCTRL, EvdevCodes.KEY_LEFTSHIFT }, key = 30 }
		local result = injector.inject_template(2, {
			{ text = "ab" }, { chord = chord }, { left = 2 }, { terminator = " " } })
		helpers.assert_true(result.ok, tostring(result.error))
		local expected = presses({ EvdevCodes.KEY_BACKSPACE, EvdevCodes.KEY_BACKSPACE, code_of.a, code_of.b })
		expected[#expected + 1] = EvdevCodes.KEY_LEFTCTRL .. ":1"
		expected[#expected + 1] = EvdevCodes.KEY_LEFTSHIFT .. ":1"
		expected[#expected + 1] = "30:1"
		expected[#expected + 1] = "30:0"
		expected[#expected + 1] = EvdevCodes.KEY_LEFTSHIFT .. ":0"
		expected[#expected + 1] = EvdevCodes.KEY_LEFTCTRL .. ":0"
		for _, press in ipairs(presses({ EvdevCodes.KEY_LEFT, EvdevCodes.KEY_LEFT, code_of[" "] })) do
			expected[#expected + 1] = press
		end
		helpers.assert_eq(table.concat(events, " "), table.concat(expected, " "))
	end)

	helpers.it("an empty segment only erases (hotstring-templates)", function()
		local injector, events = with_recorder("")
		local result = injector.inject_template(3, {})
		helpers.assert_true(result.ok, tostring(result.error))
		helpers.assert_eq(table.concat(events, " "), table.concat(presses({
			EvdevCodes.KEY_BACKSPACE, EvdevCodes.KEY_BACKSPACE, EvdevCodes.KEY_BACKSPACE }), " "))
	end)

	helpers.it("refuses malformed arguments without writing a key (hotstring-templates)", function()
		local injector, events = with_recorder("a")
		local result = injector.inject_template("2", {})
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(#events, 0)
	end)

	helpers.it("stops the transaction when the destination admission refuses (hotstring-templates)", function()
		local injector, events = with_recorder("a")
		local result = injector.inject_template(1, { { text = "a" } }, {
			current = function() return false end, cached = function() return false end })
		helpers.assert_eq(result.ok, false)
		helpers.assert_eq(#events, 0, "a stale destination types and erases nothing")
	end)
end)

helpers.describe("template chords (hotstring-templates)", function()
	local Chord = require("hotstrings.engine.template.chord")

	helpers.it("holds modifiers in order and presses the named key (hotstring-templates)", function()
		local resolved = Chord.resolve("ctrl+alt+shift+super+left")
		helpers.assert_eq(table.concat(resolved.mods, ","), table.concat({ EvdevCodes.KEY_LEFTCTRL,
			EvdevCodes.KEY_LEFTALT, EvdevCodes.KEY_LEFTSHIFT, EvdevCodes.KEY_LEFTMETA }, ","))
		helpers.assert_eq(resolved.key, EvdevCodes.KEY_LEFT)
	end)

	helpers.it("presses a letter where the live layout has it (hotstring-templates)", function()
		local layout = helpers.load_module("layouts.adapters.keyboard_layout")
		layout._set_table_for_test({ a = { keycode = 51, level = 1, mods = {} } })
		package.loaded["layouts.adapters.keyboard_layout"] = layout
		local chord = helpers.load_module("hotstrings.engine.template.chord")
		helpers.assert_eq(chord.resolve("ctrl+a").key, 51, "Ctrl+A is the key that types a, not the US position")
	end)

	helpers.it("names every key of the registry (hotstring-templates)", function()
		local registry = require("core.text.engine.json").decode(assert(io.open(
			helpers.driver_root() .. "/../_shared/hotstrings/data/template_variables.json", "rb")):read("*a"))
		local count = 0
		for _, name in ipairs(registry.keys) do
			count = count + 1
			helpers.assert_true(type(Chord.resolve("ctrl+" .. name).key) == "number", name .. " must resolve")
		end
		helpers.assert_true(count > 80, "the registry vocabulary was read")
	end)

	helpers.it("raises on an unknown key or modifier instead of pressing nothing (hotstring-templates)", function()
		helpers.assert_throws(function() Chord.resolve("ctrl+nonsense") end)
		helpers.assert_throws(function() Chord.resolve("hyper+a") end)
	end)

	helpers.it("holds a level modifier once with the chord's own (hotstring-templates)", function()
		local layout = helpers.load_module("layouts.adapters.keyboard_layout")
		layout._set_table_for_test({ ["."] = { keycode = 51, level = 2, mods = { "shift" } } })
		package.loaded["layouts.adapters.keyboard_layout"] = layout
		local chord = helpers.load_module("hotstrings.engine.template.chord")
		local resolved = chord.resolve("shift+period")
		helpers.assert_eq(#resolved.mods, 1, "Shift is held once")
		helpers.assert_eq(resolved.key, 51)
	end)
end)

restore_loaded()
