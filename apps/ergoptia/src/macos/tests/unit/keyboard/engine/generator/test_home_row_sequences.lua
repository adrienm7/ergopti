--- tests/unit/keyboard/engine/generator/test_home_row_sequences.lua

--- ==============================================================================
--- MODULE: Home Row Key Sequences Through Karabiner (Hammerspoon)
--- DESCRIPTION:
--- What an application reads when home row keys overlap, roll, wait past their
--- delay or are armed on the layer, for each of the home row's switches, and that
--- no modifier stays down afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local HomeRow = require("tests.support.keyboard.engine.home_row_karabiner")

local ANY_HAND = { opposite_hand = false }

local function typed(rows, over)
	for _, row in ipairs(rows) do
		local strokes, down = HomeRow.play(over, row[1])
		helpers.assert_eq({ row[1], strokes, down }, { row[1], row[2] })
	end
end

helpers.describe("home row sequences, either hand allowed (home-row-same-hand)", function()
	helpers.it("types a second key of the hand under the modifier already held", function()
		typed({
			{ "+f 300 +d 20 -d -f", "ctrl+d" },
			{ "+j 300 +k 20 -k -j", "ctrl+k" },
			{ "+f 300 +d 20 -d +d 20 -d -f", "ctrl+d ctrl+d" },
			{ "+f 300 +d 20 -d +s 20 -s -f", "ctrl+d ctrl+s" },
			{ "+f 300 +a 20 -a -f +j -j", "ctrl+a j" },
			{ "+f 300 +d 300 +s 20 -s -d -f", "ctrl+shift+s" },
		}, ANY_HAND)
	end)
end)

helpers.describe("home row random strikes, either hand allowed (home-row-same-hand-balance)", function()
	helpers.it("leaves no modifier down, whatever is struck", function()
		local rules = HomeRow.rules(ANY_HAND)
		local keys = { "a", "s", "d", "f", "j", "k", "r", "spacebar" }
		local state = 20261226
		local function draw(limit)
			state = (state * 16807) % 2147483647
			return state % limit + 1
		end
		for round = 1, 60 do
			local engine = HomeRow.engine(rules)
			for _ = 1, 40 do
				engine:advance(draw(250))
				local key = keys[draw(#keys)]
				if engine.sessions[key] then engine:up(key, true) else engine:down(key) end
			end
			for _, key in ipairs(keys) do
				if engine.sessions[key] then engine:up(key, true) end
				engine:advance(5)
			end
			engine:advance(2000)
			helpers.assert_nil(next(engine:pressed()), "round " .. round .. ": a modifier stays down")
		end
	end)
end)
