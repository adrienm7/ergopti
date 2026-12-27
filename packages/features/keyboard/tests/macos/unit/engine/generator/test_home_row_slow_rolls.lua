--- tests/unit/keyboard/engine/generator/test_home_row_slow_rolls.lua

--- ==============================================================================
--- MODULE: Slow Rolls On One Hand Lose No Letter (macOS)
--- DESCRIPTION:
--- The shared corpus holds one slow roll of each kind. Here every order of three
--- letters of either hand, all down past the delay and let go in every order, types
--- the three in the order struck: a letter let go under the modifiers of a later one
--- was lost.
--- ==============================================================================

local helpers = require("tests.helpers")
local HomeRow = require("tests.support.keyboard.engine.home_row_karabiner")

-- The orders of three things.
local ORDERS = { { 1, 2, 3 }, { 1, 3, 2 }, { 2, 1, 3 }, { 2, 3, 1 }, { 3, 1, 2 }, { 3, 2, 1 } }
local HANDS = { { "a", "s", "d", "f" }, { "semicolon", "l", "k", "j" } }

--- Strikes three letters in one order, holds them past the delay, lets them go in
--- another; returns what was typed and a modifier left down.
local function roll(rules, letters, struck, let_go)
	local engine = HomeRow.engine(rules)
	for _, index in ipairs(struck) do
		engine:down(letters[index])
		engine:advance(20)
	end
	engine:advance(220)
	for _, index in ipairs(let_go) do
		engine:up(letters[index], true)
		engine:advance(20)
	end
	return HomeRow.strokes(engine), next(engine:pressed())
end

--- Every roll of three letters, against the letters struck.
local function all_typed(letters)
	local rules = HomeRow.rules()
	for _, struck in ipairs(ORDERS) do
		local wanted = table.concat({ letters[struck[1]], letters[struck[2]], letters[struck[3]] }, " ")
		for _, let_go in ipairs(ORDERS) do
			local typed, down = roll(rules, letters, struck, let_go)
			helpers.assert_eq({ typed, down }, { wanted }, wanted .. ", let go as " .. table.concat(let_go, " "))
		end
	end
end

helpers.describe("Slow rolls on one hand (home-row-slow-rolls)", function()
	for side, hand in ipairs(HANDS) do
		for left_out = 1, #hand do
			local letters = {}
			for index, letter in ipairs(hand) do
				if index ~= left_out then letters[#letters + 1] = letter end
			end
			helpers.it("types " .. table.concat(letters, ", ") .. " in the order struck, hand " .. side, function()
				all_typed(letters)
			end)
		end
	end
end)
