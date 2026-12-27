--- tests/unit/keyboard/tap_hold/engine/test_engine_roll_steps.lua

--- ==============================================================================
--- MODULE: The Steps Of A Decided Key (Linux)
--- DESCRIPTION:
--- A typing key decided after others were struck over it: each held-back key
--- runs as it would alone, on its own keyboard, with its own action, in a step
--- of its own window.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bench = require("tests.unit.keyboard.tap_hold.engine.engine_bench")
local send, spell, steps, from = Bench.send, Bench.spell, Bench.steps, Bench.from

local UP, DOWN, REPEAT = Bench.UP, Bench.DOWN, Bench.REPEAT
local CAPS, SPACE, TAB, ESC, CTRL, SHIFT, A, B = 58, 57, 15, 1, 29, 42, 30, 48

local function roll(tap, hold)
	return { tap_action = tap, hold_modifier = hold, time_activation_seconds = 0.2 }
end

local function engine(keys, over)
	local all = { caps_lock = roll("caps_lock", "ctrl") }
	for id, key in pairs(keys or {}) do all[id] = key end
	local e = Bench.engine(all, { roll_keys = { "caps_lock", "space" } })
	for name, value in pairs(over or {}) do e[name] = value end
	return e
end

--- CapsLock down, then `struck` pressed over it, one every ten milliseconds.
local function press_over(e, struck)
	e:process(CAPS, DOWN, 1000)
	local answer
	for index, code in ipairs(struck) do answer = { e:process(code, DOWN, 1000 + 10 * index) } end
	return answer
end

local function action_cases()
	helpers.it("runs the first held-back action, under its own name", function()
		local e = engine({ escape = { tap_action = "copy" }, delete = { tap_action = "paste" } })
		local answer = press_over(e, { ESC, 111 })
		helpers.assert_eq({ spell(answer[1]), answer[2], answer[3], answer[4] }, { "58v 58^", "copy", "tap_hold__escape" })
		local single = engine({ escape = { tap_action = "copy" } })
		press_over(single, { ESC })
		local rows, tap, binding = single:process(CAPS, UP, 1100)
		helpers.assert_eq({ spell(rows), tap, binding }, { "58v 58^", "copy", "tap_hold__escape" })
	end)

	helpers.it("runs an action fired by the release of the key struck under the hold", function()
		local e = engine({ left_shift = roll("copy", "shift") })
		e.by_code[SHIFT].threshold_ms = 200
		press_over(e, { SHIFT })
		local rows, tap, binding = e:process(SHIFT, UP, 1080)
		helpers.assert_eq({ spell(rows), tap, binding }, { "29v 42v 42^", "copy", "tap_hold__left_shift" })
	end)

	helpers.it("gives every step its own action and window", function()
		local e = engine({ escape = { tap_action = "copy" }, delete = { tap_action = "paste" } })
		local port = Bench.capture(e)
		local answer = press_over(e, { ESC, 111 })
		helpers.assert_eq(steps(answer[4]), { "58v 58^ @58", " > copy/tap_hold__escape @1", " > paste/tap_hold__delete @111" })
		for index, step in ipairs(answer[4]) do helpers.assert_true(step.origin == port.tokens[index]) end
		helpers.assert_true(answer[4][1].rows ~= answer[1])
		local struck = engine({ left_shift = roll("copy", "shift") })
		Bench.capture(struck)
		press_over(struck, { SHIFT })
		helpers.assert_eq(steps((select(4, struck:process(SHIFT, UP, 1080)))),
			{ "29v @58", "42v @42", "42^ > copy/tap_hold__left_shift @42" })
	end)

	helpers.it("holds a layer for the key struck and let go under it, and gives it back", function()
		local e = Bench.engine({ space = { tap_action = "space", hold_layer = "nav", time_activation_seconds = 0.2 } },
			{ roll_keys = { "space" }, nav_layer = { [A] = { mods = {}, keys = { 105 } } } })
		send(e, SPACE, DOWN, 1000)
		send(e, A, DOWN, 1010)
		helpers.assert_eq({ send(e, A, UP, 1020), e.layer_depth }, { "105v 105^", 1 })
		helpers.assert_eq({ send(e, SPACE, UP, 1100), e.layer_depth, send(e, A, DOWN, 1200) }, { "", 0, "pass" })
	end)
end

local function decision_cases()
	helpers.it("masks a lone Alt taken past the threshold, not one that was used", function()
		local e = Bench.engine({ space = roll("space", "alt") }, { roll_keys = { "space" } })
		send(e, SPACE, DOWN, 1000)
		helpers.assert_eq(spell(e:tick(1201)), "56v")
		helpers.assert_eq(send(e, SPACE, UP, 1300), "194v 194^ 56^")
		send(e, SPACE, DOWN, 2000)
		send(e, A, DOWN, 2010)
		helpers.assert_eq(send(e, A, UP, 2020), "56v 30v 30^")
		helpers.assert_eq(send(e, SPACE, UP, 2100), "56^")
	end)

	helpers.it("waits as long as the key struck repeats, and swallows its repeats", function()
		local e = engine()
		press_over(e, { A })
		helpers.assert_eq({ send(e, A, REPEAT, 1020), e.undecided, #e.held[CAPS].queue }, { "", CAPS, 1 })
		local rows = e:process(CAPS, UP, 1100)
		helpers.assert_eq(rows, { { code = CAPS, value = DOWN }, { code = CAPS, value = UP },
			{ code = A, value = DOWN, physical = true } })
	end)

	helpers.it("decides a typing key struck over another only once, in the window it was struck in", function()
		local e = engine({ space = roll("space", "shift") })
		local port = Bench.capture(e)
		press_over(e, { SPACE })
		helpers.assert_eq(steps((select(4, e:process(CAPS, UP, 1100)))), { "58v 58^ @58", " @57" })
		helpers.assert_eq({ e.undecided, #port.tokens }, { SPACE, 2 })
		local _, _, _, journal = e:process(SPACE, UP, 1120)
		helpers.assert_eq({ steps(journal), journal[1].origin == port.tokens[2] }, { { "57v 57^ @57" }, true })
	end)

	helpers.it("lists the steps of a typing key tapped under another's hold", function()
		for _, case in ipairs({ { nil, { "29v @58", "57v @57", "57^ @57" } },
			-- The layout answers before the hold reaches the desktop: the key is decided in its turn.
			{ function() return {} end, { "29v @58", " @57", "57v 57^ @57" } } }) do
			local e = engine({ space = roll("space", "shift") }, { held_modifiers = case[1] })
			Bench.capture(e)
			press_over(e, { SPACE })
			local rows, _, _, journal = e:process(SPACE, UP, 1050)
			helpers.assert_eq({ spell(rows), steps(journal) }, { "29v 57v 57^", case[2] })
		end
	end)
end

local function port_cases()
	helpers.it("takes another capture only once every window is delivered", function()
		local e = engine()
		local port = Bench.capture(e)
		send(e, CAPS, DOWN, 1000)
		send(e, CAPS, UP, 1100)
		local function install() return e:set_roll_origin_capture(function() end, function() end) end
		helpers.assert_eq(install(), false, "a window is not delivered yet")
		helpers.assert_eq({ e:commit_roll_origin(port.tokens[1]) }, { true, true })
		helpers.assert_eq(install(), true)
	end)

	helpers.it("gives back the windows not delivered once, and then knows none of them", function()
		local e = engine()
		local port = Bench.capture(e)
		press_over(e, { A })
		local left = e:take_roll_origins()
		table.sort(left, function(first, second) return first.at_ms < second.at_ms end)
		helpers.assert_eq({ #left, left[1] == port.tokens[1], left[2] == port.tokens[2] }, { 2, true, true })
		helpers.assert_eq({ e:take_roll_origins(), (e:commit_roll_origin(port.tokens[1])) }, { {}, false })
	end)

	helpers.it("records the modifier the hand and the hold share in the step it belongs to", function()
		local e = engine()
		Bench.capture(e)
		press_over(e, { CTRL })
		local rows, _, _, journal = e:process(CTRL, UP, 1050)
		local down = { code = CTRL, value = DOWN, physical = true, holder = "hold" }
		local up = { code = CTRL, value = UP, physical = true, holder = "hold" }
		helpers.assert_eq({ journal[2].rows, journal[3].rows, #rows, e:take_custody() }, { { down }, { up }, 3, {} })
		helpers.assert_eq({ (e:process(CTRL, DOWN, 1060)), e:take_custody() }, { {}, { down } }, "decided: recorded apart again")
	end)

	helpers.it("records them apart when no window is captured", function()
		local e = engine()
		press_over(e, { CTRL })
		helpers.assert_eq(send(e, CTRL, UP, 1050), "29v")
		helpers.assert_eq(e:take_custody(), { { code = CTRL, value = DOWN, physical = true, holder = "hold" },
			{ code = CTRL, value = UP, physical = true, holder = "hold" } })
	end)

	helpers.it("records the hold pressed over a modifier the hand has down, in the hold's own step", function()
		local e = engine()
		Bench.capture(e)
		send(e, CTRL, DOWN, 900)
		press_over(e, { A })
		local _, _, _, journal = e:process(A, UP, 1050)
		helpers.assert_eq({ journal[1].rows, e:take_custody() },
			{ { { code = CTRL, value = DOWN, physical = false, holder = "hold" } }, {} })
	end)

	helpers.it("sends nothing more once a window is lost between two steps", function()
		local e = engine({ space = roll("space", "shift") })
		local port = Bench.capture(e)
		e:process(CAPS, DOWN, 1000, from("a"))
		e:process(SPACE, DOWN, 1010, from("a"))
		local checks = 0
		port.current_now = function() checks = checks + 1 return checks <= 3 end
		local answer = { e:process(SPACE, DOWN, 1020, from("b")) }
		helpers.assert_eq({ spell(answer[1]), answer[4] }, { "58v 58^", { refused = true } })
	end)

	helpers.it("lets the port's own failure out, and is usable after it", function()
		local fails = true
		local e = Bench.engine({ caps_lock = roll("caps_lock", "ctrl"), escape = { tap_action = "copy" } }, { roll_keys = { "caps_lock" },
			tap_blocked = function() if fails then error("the switch is unreadable", 0) end return false end })
		Bench.capture(e)
		press_over(e, { ESC })
		local ok, err = pcall(e.process, e, CAPS, UP, 1100)
		helpers.assert_eq({ ok, err }, { false, "the switch is unreadable" })
		fails = false
		e:process(ESC, UP, 1200)
		send(e, CTRL, DOWN, 1300)
		send(e, SHIFT, DOWN, 1310)
		local hold = e:combination_hold({ mods = { CTRL } })
		helpers.assert_eq({ hold, #e:take_custody() }, { {}, 1 }, "outside a decision, an edge is recorded apart")
	end)
end

local function keyboard_cases()
	helpers.it("keeps the keyboard of a held-back key: only its own release lets it go", function()
		for _, captured in ipairs({ false, true }) do
			local e = engine({ tab = roll("copy", "alt") })
			if captured then Bench.capture(e) end
			e:process(CAPS, DOWN, 1000, from("a"))
			e:process(TAB, DOWN, 1010, from("b"))
			helpers.assert_eq(spell((e:process(CAPS, UP, 1100, from("a")))), "58v 58^ 56v")
			helpers.assert_eq({ spell((e:process(TAB, UP, 1110, from("a")))), e.held[TAB] ~= nil }, { "", true })
			local rows, tap = e:process(TAB, UP, 1120, from("b"))
			helpers.assert_eq({ spell(rows), tap }, { "194v 194^ 56^", "copy" })
		end
	end)

	helpers.it("keeps a held-back key physically down for the rules that ask", function()
		local e = engine()
		press_over(e, { B })
		e:process(CAPS, UP, 1100)
		helpers.assert_eq({ e.physical_down[B], e.physical_down[CAPS] }, { true })
	end)
end

helpers.describe("a decided key's actions (engine-roll-steps)", action_cases)
helpers.describe("a decided key's decision (engine-roll-steps)", decision_cases)
helpers.describe("a decided key's windows (engine-roll-steps)", port_cases)
helpers.describe("a decided key's keyboards (engine-roll-steps)", keyboard_cases)
