--- tests/unit/platform/input/keyboard_hook/state/test_number_row_typing.lua

--- ==============================================================================
--- MODULE: The Number Row Typed In The Chosen Order
--- DESCRIPTION:
--- A French row types symbols alone and digits with Shift; the user may ask for
--- the reverse. The hook then presses the Shift the wanted character needs, or
--- lifts the one held, around the key itself, and tells the hotstrings what the
--- application really received.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_state_rows")

local SHIFT, RIGHT_SHIFT, KEY_1, KEY_0 = 42, 54, 2, 11
local DOWN, REPEAT, UP = 1, 2, 0

--- Sends one edge and returns what reached the desktop.
local function edge(s, code, value, at_ms, id)
	s.edge(id or "a", code, value, at_ms)
	return Rows.wire(s)
end

--- Checks that a key goes through as itself.
local function check_untouched(s, code, message)
	helpers.assert_eq(edge(s, code, DOWN, 500), code .. ":1", message)
	helpers.assert_eq(edge(s, code, UP, 510), code .. ":0", message .. ", released")
end

helpers.describe("keyboard hook: digits typed without Shift", function()

	helpers.it("presses Shift around the key alone, and says the digit was typed", function()
		Rows.with_rows(nil, function(s, row)
			helpers.assert_eq(s.started, true)
			helpers.assert_eq(edge(s, KEY_1, DOWN, 10), "42:1 2:1 42:0", "Shift wraps the press")
			helpers.assert_eq(Rows.typed(row), "1")
			helpers.assert_eq(edge(s, KEY_1, REPEAT, 400), "42:1 2:2 42:0", "each repeat needs its Shift too")
			helpers.assert_eq(Rows.typed(row), "1")
			helpers.assert_eq(edge(s, KEY_1, UP, 500), "2:0")
			helpers.assert_eq(Rows.count(row, "release"), 1, "the layout state hears of one release")
			helpers.assert_eq(next(s.broker.view().owners), nil, "nothing stays pressed")
		end)
	end)

	helpers.it("lifts the held Shift to type the symbol, then gives it back", function()
		for _, shift in ipairs({ SHIFT, RIGHT_SHIFT }) do
			Rows.with_rows(nil, function(s, row)
				helpers.assert_eq(edge(s, shift, DOWN, 10), shift .. ":1")
				helpers.assert_eq(edge(s, KEY_1, DOWN, 20), shift .. ":0 2:1 " .. shift .. ":1")
				helpers.assert_eq(Rows.typed(row), "&")
				helpers.assert_eq(edge(s, KEY_1, UP, 30), "2:0")
				helpers.assert_eq(edge(s, shift, UP, 40), shift .. ":0")
				helpers.assert_eq(next(s.broker.view().owners), nil)
			end)
		end
	end)

	helpers.it("lifts both held Shifts and gives them back in reverse order", function()
		Rows.with_rows(nil, function(s, row)
			edge(s, SHIFT, DOWN, 10)
			edge(s, RIGHT_SHIFT, DOWN, 20)
			helpers.assert_eq(edge(s, KEY_1, DOWN, 30), "42:0 54:0 2:1 54:1 42:1")
			helpers.assert_eq(Rows.typed(row), "&")
		end)
	end)

	helpers.it("lifts one Shift held on another keyboard once", function()
		Rows.with_rows(nil, function(s, row)
			edge(s, SHIFT, DOWN, 10, "a")
			edge(s, SHIFT, DOWN, 20, "b")
			helpers.assert_eq(edge(s, KEY_1, DOWN, 30, "b"), "42:0 2:1 42:1", "one key code, one lift")
			helpers.assert_eq(Rows.typed(row), "&")
		end)
	end)

	helpers.it("covers the ten keys of the row and no key beside them", function()
		Rows.with_rows(nil, function(s, row)
			for code = KEY_1, KEY_0 do
				helpers.assert_eq(edge(s, code, DOWN, code * 10), "42:1 " .. code .. ":1 42:0", "key " .. code)
				helpers.assert_eq(Rows.typed(row), Rows.DIGITS[code - 1], "digit of key " .. code)
				edge(s, code, UP, code * 10 + 5)
			end
			check_untouched(s, 1, "Escape, before the row")
			check_untouched(s, 12, "the key after the row")
		end)
	end)

	helpers.it("leaves every chord native", function()
		for role, modifier in pairs({ ctrl = 29, alt = 56, super = 125, altgr = 100 }) do
			Rows.with_rows(nil, function(s)
				edge(s, modifier, DOWN, 10)
				check_untouched(s, KEY_1, "a digit key under " .. role)
			end)
		end
	end)

	helpers.it("types a second keyboard's same key once while the first holds it", function()
		Rows.with_rows(nil, function(s, row)
			edge(s, KEY_1, DOWN, 10, "a")
			Rows.typed(row)
			helpers.assert_eq(edge(s, KEY_1, DOWN, 20, "b"), "42:1 42:0", "the desktop already holds the key")
			helpers.assert_eq(Rows.typed(row), "", "so no second digit was typed")
			helpers.assert_eq(edge(s, KEY_1, UP, 30, "a"), "")
			helpers.assert_eq(edge(s, KEY_1, UP, 40, "b"), "2:0", "the last hand off the key releases it")
		end)
	end)

end)

helpers.describe("keyboard hook: symbols typed without Shift", function()

	helpers.it("adds nothing when the layout already types the wanted character", function()
		Rows.with_rows({ mode = "symbols" }, function(s, row)
			helpers.assert_eq(edge(s, KEY_1, DOWN, 10), "2:1")
			helpers.assert_eq(Rows.typed(row), "&")
			helpers.assert_eq(edge(s, KEY_1, UP, 20), "2:0")
			edge(s, SHIFT, DOWN, 30)
			helpers.assert_eq(edge(s, KEY_1, DOWN, 40), "2:1", "a Shift already held is the one needed")
			helpers.assert_eq(Rows.typed(row), "1")
		end)
	end)

end)

helpers.describe("keyboard hook: the number row left native", function()

	helpers.it("never opens the native observers in the native order", function()
		Rows.with_rows({ mode = "native" }, function(s, row)
			helpers.assert_eq(s.hook.number_row_mode(), "native")
			helpers.assert_eq(row.opened, 0)
			check_untouched(s, KEY_1, "a digit key")
		end)
	end)

	helpers.it("types a game's row natively while the gate says so", function()
		Rows.with_rows(nil, function(s, row)
			local playing = true
			s.hook.set_number_row_native_gate(function() return playing end)
			check_untouched(s, KEY_1, "in game mode")
			playing = false
			Rows.typed(row)
			helpers.assert_eq(edge(s, KEY_1, DOWN, 600), "42:1 2:1 42:0", "out of the game")
			playing = true
			helpers.assert_eq(edge(s, KEY_1, REPEAT, 900), "42:1 2:2 42:0", "the held key finishes as it began")
			helpers.assert_eq(edge(s, KEY_1, UP, 950), "2:0")
			helpers.assert_eq(Rows.count(row, "release"), 1)
		end)
	end)

	helpers.it("keeps the key native when the layout has no plan for it", function()
		for _, port in ipairs({ "prepare", "preview" }) do
			Rows.with_rows(nil, function(s, row)
				row.answer[port] = function() return nil end
				check_untouched(s, KEY_1, "no answer from " .. port)
				helpers.assert_eq(Rows.typed(row), "&", "the layout's own character")
				helpers.assert_eq(Rows.count(row, "retire"), port == "preview" and 1 or 0, "a prepared plan is given back")
			end)
		end
	end)

	helpers.it("hands a consumed digit to the layout state and types nothing", function()
		local seen = {}
		Rows.with_rows({ session = { on_consume = function(_, detail) seen[#seen + 1] = detail.char; return true end } },
			function(s, row)
				helpers.assert_eq(edge(s, KEY_1, DOWN, 10), "")
				helpers.assert_eq(edge(s, KEY_1, UP, 20), "")
				helpers.assert_eq(table.concat(seen), "1", "the consumer reads the digit the row would type")
				helpers.assert_eq(Rows.count(row, "suppress"), 1)
				helpers.assert_eq(Rows.typed(row), "")
			end)
	end)

end)
