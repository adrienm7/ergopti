--- tests/unit/hotstrings/engine/expander/test_output_keys.lua

--- ==============================================================================
--- MODULE: Keys pressed between the texts of an output (Linux)
--- DESCRIPTION:
--- Records the events the output keys press: a shortcut, the Left arrows of a
--- cursor mark, a named key repeated, the chord of each line break, and the
--- split of a template into what is typed and the terminator typed last.
--- ==============================================================================

local helpers = require("tests.helpers")
local OutputKeys = require("hotstrings.engine.expander.output_keys")

local ENTER, CTRL, SHIFT, ALT, LEFT = 28, 29, 42, 56, 105

--- @return function emit, table events The events as « code:value ».
local function recorder()
	local events = {}
	return function(tx, code, value, label)
		assert(tx == "tx", "every key belongs to the output transaction")
		assert(type(label) == "string" and label ~= "", "a refused key is named")
		events[#events + 1] = code .. ":" .. value
	end, events
end

local function pressed(fn)
	local emit, events = recorder()
	fn(emit)
	return table.concat(events, " ")
end

helpers.describe("the keys of an output (linux-output-keys)", function()
	helpers.it("holds a chord's modifiers around its key and lets them go in reverse", function()
		helpers.assert_eq(pressed(function(emit)
			OutputKeys.press(emit, "tx", { chord = { mods = { CTRL, SHIFT }, key = 30 } })
		end), "29:1 42:1 30:1 30:0 42:0 29:0")
	end)

	helpers.it("presses Left once per step of a cursor mark", function()
		helpers.assert_eq(OutputKeys.KEY_LEFT, LEFT)
		helpers.assert_eq(pressed(function(emit) OutputKeys.press(emit, "tx", { left = 3 }) end),
			"105:1 105:0 105:1 105:0 105:1 105:0")
		helpers.assert_eq(pressed(function(emit) OutputKeys.press(emit, "tx", { left = 0 }) end), "")
	end)

	helpers.it("presses a named key as many times as asked", function()
		helpers.assert_eq(pressed(function(emit)
			OutputKeys.press(emit, "tx", { entry = { linux = 15 }, count = 2 })
		end), "15:1 15:0 15:1 15:0")
	end)

	helpers.it("types each line break with the chord the application takes", function()
		local expected = {
			enter = { ENTER },
			shift_enter = { SHIFT, ENTER },
			alt_enter = { ALT, ENTER },
			ctrl_enter = { CTRL, ENTER },
		}
		for chord, codes in pairs(expected) do
			local want = {}
			if codes[2] then
				want = { codes[1] .. ":1", ENTER .. ":1", ENTER .. ":0", codes[1] .. ":0" }
			else
				want = { ENTER .. ":1", ENTER .. ":0" }
			end
			helpers.assert_eq(pressed(function(emit) OutputKeys.line_break(emit, "tx", chord) end),
				table.concat(want, " "), chord)
		end
	end)

	helpers.it("keeps the last terminator apart and every other atom in order", function()
		local early, move = { terminator = "space" }, { left = 1 }
		local parts, terminator = OutputKeys.template_parts({
			{ text = "ab" }, { line_break = true }, early, move, { terminator = "enter" },
		})
		helpers.assert_eq(terminator, "enter")
		helpers.assert_eq(#parts, 4)
		helpers.assert_eq(parts[1].text, "ab")
		helpers.assert_true(parts[2].line_break == true)
		helpers.assert_true(parts[3].key == early, "a terminator in the middle is typed where it stands")
		helpers.assert_true(parts[4].key == move)
		local only, none = OutputKeys.template_parts({ { text = "x" } })
		helpers.assert_eq(#only, 1)
		helpers.assert_nil(none)
	end)
end)
