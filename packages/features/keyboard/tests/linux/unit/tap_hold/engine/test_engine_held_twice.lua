--- tests/unit/keyboard/tap_hold/engine/test_engine_held_twice.lua

--- ==============================================================================
--- MODULE: Keys Held Twice (Linux)
--- DESCRIPTION:
--- A key the hand and a hold, or two holds, keep down at once: what goes to the
--- desktop, what is only recorded as held, and what a stop still has to lift.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bench = require("tests.unit.keyboard.tap_hold.engine.engine_bench")
local engine, send, spell = Bench.engine, Bench.send, Bench.spell

local UP, DOWN, REPEAT = Bench.UP, Bench.DOWN, Bench.REPEAT
local CAPS, LALT, WIN, ALTGR, CTRL, SHIFT, A, ENTER, F24 = 58, 56, 125, 100, 29, 42, 30, 28, 194

local function hold(modifier, tap)
	return { tap_action = tap or "copy", hold_modifier = modifier, time_activation_seconds = 0.2 }
end

local function record(code, value, physical)
	return { code = code, value = value, physical = physical, holder = "hold" }
end

local function custody_cases()
	helpers.it("names as held only the engine's own row, unchanged", function()
		local e = engine({ caps_lock = hold("ctrl") })
		local row = e:process(CAPS, DOWN, 1000)[1]
		helpers.assert_eq(e:output_holder(row), "hold")
		helpers.assert_eq(engine():output_holder(row), nil, "another engine's row")
		helpers.assert_eq(e:output_holder({ code = CTRL, value = DOWN }), nil, "a copy")
		row.code = A
		helpers.assert_eq(e:output_holder(row), nil, "another key")
		row.code, row.value = CTRL, UP
		helpers.assert_eq(e:output_holder(row), nil, "another edge")
		row.value = DOWN
		helpers.assert_eq(e:output_holder(row), "hold")
	end)

	helpers.it("records each edge it keeps from the desktop, once, in order", function()
		local e = engine({ caps_lock = hold("ctrl") })
		helpers.assert_eq({ send(e, CTRL, DOWN, 900), e:take_custody() }, { "pass", {} })
		helpers.assert_eq(send(e, CAPS, DOWN, 1000), "")
		helpers.assert_eq(send(e, CTRL, UP, 1010), "")
		helpers.assert_eq(send(e, CTRL, DOWN, 1020), "")
		helpers.assert_eq(send(e, CAPS, UP, 1500), "")
		helpers.assert_eq(e:take_custody(), { record(CTRL, DOWN, false), record(CTRL, UP, true), record(CTRL, DOWN, true),
			record(CTRL, UP, false) })
		helpers.assert_eq(e:take_custody(), {})
	end)

	helpers.it("knows a key the hand holds as down however long it repeats", function()
		local e = engine({ caps_lock = hold("ctrl"), tab = hold("shift") })
		helpers.assert_eq({ send(e, CTRL, DOWN, 900), send(e, CTRL, REPEAT, 1200), send(e, CTRL, REPEAT, 1230) }, { "pass", "pass", "pass" })
		helpers.assert_eq({ send(e, 15, DOWN, 1300), send(e, 15, UP, 1310) }, { "pass", "pass" }, "Ctrl+Tab")
		helpers.assert_eq({ send(e, CAPS, DOWN, 1400), send(e, CTRL, REPEAT, 1410), send(e, CAPS, UP, 1900) }, { "", "pass", "" })
	end)

	helpers.it("records on a stop the hold of a key the hand still has down", function()
		local e = engine({ caps_lock = hold("ctrl") })
		send(e, CTRL, DOWN, 900)
		send(e, CAPS, DOWN, 1000)
		e:take_custody()
		helpers.assert_eq(spell(e:release_all()), "")
		helpers.assert_eq(e:take_custody(), { record(CTRL, UP, false) })
	end)
end

local function order_cases()
	helpers.it("lifts on a stop only what is still held, whichever hold went first", function()
		local keys = { caps_lock = hold("ctrl"), left_alt = hold("shift") }
		for _, case in ipairs({ { CAPS, "42^" }, { LALT, "29^" } }) do
			local e = engine(keys)
			send(e, CAPS, DOWN, 1000)
			send(e, LALT, DOWN, 1010)
			send(e, case[1], UP, 1020)
			helpers.assert_eq(spell(e:release_all()), case[2])
		end
		local alone = engine(keys)
		send(alone, CAPS, DOWN, 1000)
		send(alone, CAPS, UP, 1500)
		helpers.assert_eq(spell(alone:release_all()), "")
	end)

	helpers.it("lifts three holds of one key with the last of them", function()
		local e = engine({ caps_lock = hold("ctrl"), left_alt = hold("ctrl"), win = hold("ctrl") })
		helpers.assert_eq({ send(e, CAPS, DOWN, 1000), send(e, LALT, DOWN, 1010), send(e, WIN, DOWN, 1020) }, { "29v", "", "" })
		helpers.assert_eq({ send(e, LALT, UP, 1500), send(e, CAPS, UP, 1510), send(e, WIN, UP, 1520) }, { "", "", "29^" })
	end)
end

--- The rows a tap types while its key is down already.
local function lifted_and_restored(code)
	return { { code = code, value = UP, handoff = "suspended" }, { code = code, value = DOWN, handoff = "restored" } }
end

local function typed_cases()
	helpers.it("types a tapped Enter by lifting the one the hand or the layer holds", function()
		local e = engine({ caps_lock = { tap_action = "enter" } })
		send(e, ENTER, DOWN, 900)
		helpers.assert_eq((e:process(CAPS, DOWN, 1000)), lifted_and_restored(ENTER))
		local layer = engine({ caps_lock = { tap_action = "enter" } })
		local _, state = layer:combination_hold({ mods = { ENTER } })
		helpers.assert_eq((layer:process(CAPS, DOWN, 1000)), lifted_and_restored(ENTER))
		layer:combination_release(state)
		helpers.assert_eq((layer:process(CAPS, REPEAT, 1100)), { { code = ENTER, value = DOWN }, { code = ENTER, value = UP } })
	end)

	helpers.it("masks a lone Alt or Super going up now, and only then", function()
		for modifier, code in pairs({ alt = LALT, win = WIN, alt_gr = ALTGR }) do
			local e = engine({ caps_lock = hold(modifier) })
			send(e, CAPS, DOWN, 1000)
			helpers.assert_eq((e:process(CAPS, UP, 1500)), { { code = F24, value = DOWN, mask = true },
				{ code = F24, value = UP, mask = true }, { code = code, value = UP } }, modifier)
		end
		local shared = engine({ caps_lock = hold("alt"), win = hold("alt") })
		shared:combination_hold({ mods = { LALT } })
		send(shared, CAPS, DOWN, 1000)
		helpers.assert_eq(send(shared, CAPS, UP, 1500), "", "another hold keeps Alt down")
		local hand = engine({ caps_lock = hold("alt") })
		send(hand, LALT, DOWN, 900)
		send(hand, CAPS, DOWN, 1000)
		helpers.assert_eq(send(hand, CAPS, UP, 1500), "", "the hand keeps Alt down")
	end)

	helpers.it("masks no Alt that is up already", function()
		local e = engine({ caps_lock = hold("alt") })
		local _, pair = e:combination_hold({ mods = { LALT } })
		e:release_all()
		send(e, CAPS, DOWN, 1000)
		helpers.assert_eq(spell(e:combination_release(pair)), "56^", "a pair let go of after the stop")
		for _, row in ipairs((e:process(CAPS, UP, 1500))) do helpers.assert_eq(row.code, LALT, "no masking key") end
	end)

	helpers.it("knows a modifier held by the hand, by a hold or by the layout, and no other key", function()
		local keys = { tab = hold("shift"), caps_lock = hold("ctrl") }
		local function tab_after(over, code)
			local e = engine(keys, over)
			if code then send(e, code, DOWN, 900) end
			return send(e, 15, DOWN, 1000)
		end
		helpers.assert_eq({ tab_after(), tab_after(nil, A), tab_after(nil, CTRL), tab_after(nil, CAPS) },
			{ "42v", "42v", "pass", "pass" })
		helpers.assert_eq(tab_after({ held_modifiers = function() return { ctrl = true } end }), "pass")
		helpers.assert_eq(tab_after({ held_modifiers = function() return {} end }, CTRL), "42v", "the layout names it nothing")
	end)

	helpers.it("wraps no modifier and no Caps Lock in a sticky modifier, and stays armed", function()
		local e = engine()
		e:arm_sticky(1000, { SHIFT })
		helpers.assert_eq({ send(e, CAPS, DOWN, 1010), send(e, CAPS, UP, 1020), e:sticky_armed() }, { "pass", "pass", { SHIFT } })
		helpers.assert_eq({ send(e, A, DOWN, 1100), e:sticky_armed() }, { "42v 30v" })
	end)
end

helpers.describe("a key held twice: what is recorded (engine-held-twice)", custody_cases)
helpers.describe("a key held twice: what is lifted (engine-held-twice)", order_cases)
helpers.describe("a key held twice: what is typed (engine-held-twice)", typed_cases)
