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
local LAYER_ONLY = { tap_hold = false }

-- { keys struck, what is typed }. A number waits that many ms.
local OPPOSITE_HAND = {
	{ "+f 20 +d 20 -f 20 -d", "f d" },
	{ "+f 20 +d 300 +j -j -d -f", "ctrl+shift+j" },
	{ "+f 300 +d 300 +j 20 -j -d +k 20 -k -f", "ctrl+shift+j ctrl+k" },
	{ "+f 300 +d 300 +j 20 -j -f +k 20 -k -d", "ctrl+shift+j shift+k" },
	{ "+f 20 +d 20 +j 20 -j 20 -d -f", "ctrl+shift+j" },
	{ "+a 20 +s 20 +d 20 -a 20 -s 20 -d", "a s d" },
	{ "+d 20 +s 20 +a 20 -a 20 -s 20 -d", "d s a" },
	{ "+a 20 +s 20 +d 20 +f 20 -a -s -d -f", "a s d f" },
	{ "+a 20 +s 20 +d 300 +j 20 -j -a -s -d", "shift+alt+super+j" },
	{ "+a 20 +s 20 +d 20 +j 20 -j 20 -a -s -d", "shift+alt+super+j" },
	{ "+f 20 +d 20 -d 20 -f", "f d" },
	{ "+f 300 +j 20 -j -f", "ctrl+j" },
	{ "+f 20 +j 20 -j 20 -f", "ctrl+j" },
	{ "+f 20 +j 20 -f 20 -j", "f j" },
	{ "+f 20 +j 20 +r 20 -f -j -r", "f j r" },
	{ "+f 20 +d 20 +j 20 +r 20 -f -d -j -r", "f d j r" },
	{ "+f -f 50 +f 400 +j -j -f", "f f j" },
	{ "+f -f 300 +f 400 +j -j -f", "f ctrl+j" },
	{ "+r -r 20 +f 400 +j -j -f", "r f j" },
	{ "+r -r 300 +f 400 +j -j -f", "r ctrl+j" },
	{ "+f 300 +right_command +j -j -right_command -f", "ctrl+j" },
	{ "+f 300 +d 300 -f 20 +j -j -d", "shift+j" },
	{ "+f 300 +r -r -f", "f r" },
	{ "+f 20 +r 20 -r -f", "f r" },
	{ "+f 300 +d 20 -d -f", "f d" },
	{ "+f 300 +d 20 -f -d", "f d" },
	{ "+f 300 +d 20 +j -j -d -f", "ctrl+shift+j" },
	{ "+f 20 +right_command 20 -right_command -f", "f" },
	{ "+f 300 -f", "f" },
	{ "+f 600 -f", "" },
	{ "+f 300 +a 300 +s 300 +j -j -a -s -f", "ctrl+alt+super+j" },
	{ "+f 20 +j 300 -f 20 -j", "ctrl+j" },
	{ "+f 20 +j 300 +k 20 -k -j -f", "ctrl+j ctrl+k" },
	{ "+f 20 +spacebar 20 -spacebar -f", "ctrl+spacebar" },
	{ "+f 20 +spacebar 20 -f -spacebar", "f spacebar" },
	{ "+f 20 +j 20 -j +k 20 -k -f", "ctrl+j ctrl+k" },
	{ "+f 20 +d 20 +j 20 -f 20 -j -d", "f d j" },
	{ "+f 20 +d 20 +j 20 -d 20 -j -f", "f d j" },
	{ "+f 20 +j 20 -j -f 20 +d 300 +k -k -d", "ctrl+j shift+k" },
	{ "+f 300 +j 20 -f 20 -j", "ctrl+j" },
	{ "+j 20 +k 20 +f 20 -f -j -k", "ctrl+shift+f" },
	{ "+a 20 +j 20 +s 20 -a -j -s", "a j s" },
	{ "LAYER +f 20 -f BASE +j -j", "ctrl+j" },
}

local EITHER_HAND = {
	{ "+f 20 +d 20 -d 20 -f", "ctrl+d" },
	{ "+f 20 +d 20 -f 20 -d", "f d" },
	{ "+f 300 +d 20 -d -f", "ctrl+d" },
	{ "+f 20 +d 20 -d 20 +j 20 -j -f", "ctrl+d ctrl+j" },
	{ "+f 20 +r 20 -r -f", "ctrl+r" },
	{ "+f 20 +r 20 -f -r", "f r" },
	{ "+f 20 +j 20 -j -f", "ctrl+j" },
	{ "+f 20 +d 20 -d 20 -f 20 +f 300 -f", "ctrl+d f" },
	{ "+f 300 +d 20 -d +d 20 -d -f", "ctrl+d ctrl+d" },
	{ "+f 300 +d 20 -d +s 20 -s -f", "ctrl+d ctrl+s" },
	{ "+f 300 +d 300 +s 20 -s -d -f", "ctrl+shift+s" },
	{ "+f 300 +a 20 -a -f +j -j", "ctrl+a j" },
	{ "+f 300 +r 20 -r -f", "ctrl+r" },
	{ "+f 20 +d 20 -d 20 +s 20 -s -f", "ctrl+d ctrl+s" },
	{ "+f 20 +d 20 -d 20 +d 20 -d -f", "ctrl+d ctrl+d" },
	{ "+f 20 +d 20 -d 20 +r 20 -r -f", "ctrl+d ctrl+r" },
	{ "+f 300 +d 600 -d -f", "" },
	{ "+f 300 +j 20 -j -f", "ctrl+j" },
	{ "+j 300 +k 20 -k -j", "ctrl+k" },
	{ "+f 300 +d 20 +s 20 -s -d -f", "ctrl+shift+s" },
	{ "+f 300 +d 20 -d +j -j -f", "ctrl+d ctrl+j" },
	{ "+f 300 +d 20 -d -f +j -j", "ctrl+d j" },
	{ "+f 300 +d 20 -d +r -r -f", "ctrl+d ctrl+r" },
	{ "+a 300 +s 300 +d 20 -d -a -s", "alt+super+d" },
	{ "+f 300 +d 300 -f +s 20 -s -d", "shift+s" },
}

local LAYER_ONE_SHOTS = {
	{ "LAYER +f -f BASE +j -j +j -j", "ctrl+j j" },
	{ "LAYER +f -f +d -d BASE +j -j", "ctrl+shift+j" },
	{ "LAYER +f -f +f -f BASE +j -j", "j" },
	{ "LAYER +f -f +f -f +f -f BASE +j -j", "ctrl+j" },
	{ "LAYER +f -f BASE +escape -escape +j -j", "j" },
	{ "LAYER +f 600 -f BASE +j -j", "ctrl+j" },
	{ "LAYER +f +j -j -f BASE +j -j", "ctrl+j" },
	{ "LAYER +f -f +d BASE +j -j -d +k -k", "ctrl+shift+j k" },
	{ "LAYER +f -f BASE +r -r +r -r", "ctrl+r r" },
	{ "LAYER +f -f BASE +spacebar -spacebar +r -r", "ctrl+spacebar r" },
	{ "LAYER +j -j +f -f BASE +r -r", "r" },
	{ "LAYER +a -a +s -s +d -d +f -f BASE +r -r", "ctrl+shift+alt+super+r" },
	{ "LAYER +f -f BASE +j 20 +k 20 -j -k", "ctrl+j k" },
	{ "LAYER +f -f BASE +j 300 +k -k -j", "ctrl+j k" },
	{ "LAYER +f -f +f +d -d -f BASE +j -j", "shift+j" },
	{ "+escape -escape", "escape" },
	{ "LAYER +escape -escape", "escape" },
}

-- One-shots armed while a home row key is down wait for the next key all the same.
local ARMED_UNDER_A_KEY = {
	{ "+s LAYER +f 20 -f BASE -s +u -u", "s ctrl+u" },
	{ "+s LAYER +d -d +f -f BASE -s +u -u", "s ctrl+shift+u" },
	{ "+k LAYER +f 20 -f -k 220 BASE +k LAYER +f 20 -k -f BASE +u -u", "k ctrl+k ctrl+u" },
	{ "+s 20 +f 300 LAYER +a 20 -a 20 -s 20 -f BASE 2000 +u -u", "s f super+u" },
	{ "+j 20 +l 220 LAYER +f -f 20 -j 20 -l BASE 2000 +u -u", "j l ctrl+u" },
	{ "+a +s 220 LAYER +l BASE -l -s +l -a -l", "alt+l" },
	-- A roll across the layer forgets the one-shot; a second tap of it then takes no letter.
	{ "+a 60 +f LAYER +k 220 -k BASE +k 20 -a 20 -f 20 -k LAYER +k 20 -k BASE +u -u", "a f k u" },
}

local LAYER_AND_TAP_HOLDS = {
	{ "LAYER +f -f BASE +j -j +j -j", "ctrl+j j" },
	{ "LAYER +f -f BASE +escape -escape +j -j", "j" },
	{ "LAYER +f -f BASE +d 300 +j -j -d", "ctrl+d j" },
}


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
			-- No key is down: what a hand left would modify or join the next letters.
			engine:clear()
			for _, key in ipairs({ "s", "a", "u" }) do
				engine:down(key)
				engine:advance(20)
				engine:up(key, true)
				engine:advance(400)
			end
			helpers.assert_eq(HomeRow.strokes(engine), "s a u", "round " .. round .. ": the next letters are only themselves")
		end
	end)

	helpers.it("leaves nothing for the letters struck once every key is up", function()
		typed({
			-- Each one shows one part of what the last release clears.
			{ "+l 220 +k -l +l -k -l +j 300 +u -u -j", "alt+k ctrl+u" },
			{ "+a 220 +s -a +a -a -s +a -a", "a" },
			{ "+f +d +u -d -f -u +u -u", "ctrl+d ctrl+shift+u u" },
			{ "+a +s 220 +d -s -a +a -a -d", "a" },
			{ "+l +k 300 -l +l -k +k -k -l", "k l k" },
			{ "+f +a 300 -f +f -a +a -a -f", "a f a" },
			{ "+a +s 220 -a +a -s 520 +s -a 220 +a -a -s", "s a alt+a" },
			{ "+a 520 +d -d +f -a +a -f 20 +r -a 120 -r 20 +s +a -a -s", "super+d f a r alt+a" },
			{ "+f 300 +d 20 -f 20 +s 20 -s 20 -d 300 +a 20 -a", "ctrl+shift+s a" },
			{ "+s 520 +j 20 +f 220 -s 60 +d 20 -f 520 -d 160 -j 300 +a 20 -a", "alt+j a" },
			{ "+a 20 +s 220 -a 20 +a 20 +j 60 -a 20 -s 20 -j 300 +a 20 -a", "super+j a" },
			{ "+s 220 +a 20 -s 20 +s 160 -s 20 -a 300 +u 20 -u", "u" },
		}, ANY_HAND)
	end)
end)

helpers.describe("home row sequences (home-row-sequences)", function()
	helpers.it("types and modifies overlapping keys with the opposite hand rule", function()
		typed(OPPOSITE_HAND)
	end)

	helpers.it("types and modifies overlapping keys when either hand is allowed", function()
		typed(EITHER_HAND, ANY_HAND)
	end)

	helpers.it("arms, spends and cancels the layer's one-shot modifiers", function()
		typed(LAYER_ONE_SHOTS, LAYER_ONLY)
		typed(LAYER_AND_TAP_HOLDS)
	end)

	helpers.it("keeps the one-shots armed while a home row key is down (home-row-armed-under-key)", function()
		typed(ARMED_UNDER_A_KEY)
		typed(ARMED_UNDER_A_KEY, ANY_HAND)
	end)
end)
