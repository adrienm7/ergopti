--- tests/unit/keyboard/engine/generator/test_home_row_rules.lua

--- ==============================================================================
--- MODULE: Home Row Modifiers Through Karabiner (Hammerspoon)
--- DESCRIPTION:
--- Replays common/tests/corpus/home_row/vectors.json through the Karabiner rules
--- the generator writes for the home row, in the Karabiner v16 model, and compares
--- the keystrokes an application receives. The shared machine's own events are the
--- other drivers' business: here only what is typed counts, and that no modifier
--- stays down. A case may say what macOS does instead under `macos`, with why.
--- ==============================================================================

local helpers = require("tests.helpers")
local HomeRow = require("tests.support.keyboard.engine.home_row_karabiner")

-- The modifier a corpus step `modifier on` stands for, told apart from the home row's.
local NAMES = { layer = "layer_active", modifier = "right_command" }
-- Past every delay of the corpus.
local SETTLE_MS = 2000

helpers.describe("home row corpus through the Karabiner rules", function()
	local replayed = 0
	for _, case in ipairs(HomeRow.corpus.cases) do
		local engine = HomeRow.engine(HomeRow.rules(case.settings))
		local strokes = HomeRow.replay(case, engine, NAMES)
		if strokes then
			replayed = replayed + 1
			helpers.it("(home-row-karabiner) " .. case.id, function()
				helpers.assert_eq(strokes, HomeRow.wanted(case), case.id)
				if next(engine.sessions) == nil then
					helpers.assert_nil(next(engine:pressed()), case.id .. ": a modifier stays down")
				end
				if case.macos then
					helpers.assert_true(type(case.macos.why) == "string" and case.macos.why ~= "", case.id .. ": no reason")
					helpers.assert_true(HomeRow.wanted(case) ~= HomeRow.expected(case),
						case.id .. ": macOS does the same now; drop its exception")
				end
			end)
		end
	end
	helpers.it("(home-row-karabiner-balance) whatever is struck, nothing is left waiting or down", function()
		local rules = HomeRow.rules()
		local keys = { "a", "s", "d", "f", "j", "k", "r", "u", "spacebar", "left_arrow" }
		local state = 20261224
		local function draw(limit)
			state = (state * 16807) % 2147483647
			return state % limit + 1
		end
		for round = 1, 150 do
			local engine = HomeRow.engine(rules)
			for _ = 1, 60 do
				engine:advance(draw(120))
				local key = keys[draw(#keys)]
				if engine.sessions[key] then engine:up(key, true) else engine:down(key) end
			end
			for _, key in ipairs(keys) do
				if engine.sessions[key] then engine:up(key, true) end
				engine:advance(5)
			end
			engine:advance(SETTLE_MS)
			helpers.assert_nil(next(engine:pressed()), "round " .. round .. ": a modifier stays down")
			for name, value in pairs(engine.variables) do
				if name:match("waiting") or name:match("nested") or name:match("held_left") or name:match("held_right")
					or name:match("under") or name:match("_down_") or name:match("rank") then
					helpers.assert_eq(value, 0, "round " .. round .. ": " .. name)
				end
			end
		end
	end)

	helpers.it("(home-row-test-field) leaves the letters to the window while its test field has the focus", function()
		local engine = HomeRow.engine(HomeRow.rules())
		engine.variables[require("tap_hold.engine.home_row_events").name("test_field")] = 1
		engine:down("f")
		engine:advance(SETTLE_MS)
		helpers.assert_eq(HomeRow.strokes(engine), "f", "the page reads the letter at its key-down")
		engine:up("f", true)
		helpers.assert_nil(next(engine:pressed()))
	end)

	helpers.it("replays every case a key event decides", function()
		helpers.assert_eq(replayed, HomeRow.REPLAYED, "the corpus changed: count its cases without a host-only step again")
	end)
end)

helpers.describe("the one-shots of the home row", function()
	helpers.it("(home-row-one-shots) a spent one-shot leaves nothing to the next ones", function()
		local function tap(key) return "+" .. key .. " 30 -" .. key .. " 30 " end
		-- Arms the one-shot of a key on the layer, then strikes u.
		local function armed(key) return "LAYER " .. tap(key) .. "BASE " .. tap("u") end
		local over = {}
		helpers.assert_eq(HomeRow.play(over, armed("f") .. armed("d")), "ctrl+u shift+u", "another one")
		helpers.assert_eq(HomeRow.play(over, armed("f") .. armed("f")), "ctrl+u ctrl+u", "the same one, armed and not canceled")
		-- f waits as a letter while d is armed: its release counts the armed ones, not alt.
		helpers.assert_eq(HomeRow.play(over, armed("s") .. "1000 +f 20 LAYER " .. tap("d") .. "-f 30 BASE " .. tap("u")),
			"alt+u f shift+u", "one armed under a waiting letter")
		-- A letter held as a real modifier counts, when it comes up, the one-shots still armed.
		helpers.assert_eq(HomeRow.play(over, armed("f") .. "1000 +s 300 -s 500 " .. tap("j")), "ctrl+u s j", "a hold in between")
	end)
end)
