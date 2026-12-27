--- tests/unit/keyboard/tap_hold/engine/test_engine_layer_counts.lua

--- ==============================================================================
--- MODULE: Layer Chords And Their Count (Linux)
--- DESCRIPTION:
--- A digit of the layer says how many times the next action is sent: what uses
--- the count, what keeps it, and what forgets it; and the keys a sequence
--- leaves down.
--- ==============================================================================

local helpers = require("tests.helpers")
local Bench = require("tests.unit.keyboard.tap_hold.engine.engine_bench")
local send = Bench.send

local UP, DOWN, REPEAT = Bench.UP, Bench.DOWN, Bench.REPEAT
local CAPS, LALT, THREE, J, K, L, N, M_KEY = 58, 56, 4, 36, 37, 38, 49, 50

local LAYER = { tap_action = "copy", hold_layer = "nav", time_activation_seconds = 0.2 }

local function chord(mods, ...) return { mods = mods, keys = { ... } } end

local BINDINGS = {
	[THREE] = { repeat_count = 3 },
	[J] = { chords = { chord({}, 105) }, counted = true },
	[K] = { chords = { chord({ 42 }, 102), chord({ 29, 42 }, 14) }, counted = true },
	[L] = chord({}, 107, 28),
	[N] = chord({}),
	[M_KEY] = { chords = { chord({}, 106) } },
}

local function on_layer(over)
	local e = Bench.engine({ caps_lock = LAYER, left_alt = LAYER }, { nav_layer = over or BINDINGS })
	send(e, CAPS, DOWN, 1000)
	return e
end

local function strike(e, code, at)
	return send(e, code, DOWN, at) .. " / " .. send(e, code, UP, at + 5)
end

local function count_cases()
	helpers.it("sends the next counted action that many times, its last chord held, then once again", function()
		local e = on_layer()
		helpers.assert_eq(strike(e, THREE, 1100), " / ")
		helpers.assert_eq(strike(e, J, 1200), "105v 105^ 105v 105^ 105v / 105^")
		helpers.assert_eq(strike(e, J, 1300), "105v / 105^")
	end)

	helpers.it("repeats the last chord of a sequence only", function()
		local e = on_layer()
		strike(e, THREE, 1100)
		helpers.assert_eq(strike(e, K, 1200), "42v 102v 102^ 42^ 29v 42v 14v 14^ 42^ 29^ 29v 42v 14v 14^ 42^ 29^ 29v 42v 14v / 14^ 42^ 29^")
	end)

	helpers.it("spends the count on any action sent, and keeps it over one that sends nothing", function()
		local e = on_layer()
		strike(e, THREE, 1100)
		helpers.assert_eq({ strike(e, N, 1200), strike(e, M_KEY, 1300), strike(e, J, 1400) },
			{ " / ", "106v / 106^", "105v / 105^" })
		strike(e, THREE, 1500)
		strike(e, N, 1600)
		helpers.assert_eq(strike(e, J, 1700), "105v 105^ 105v 105^ 105v / 105^")
	end)

	helpers.it("forgets an unused count when the layer is left, not while another key still holds it", function()
		local e = on_layer()
		strike(e, THREE, 1100)
		send(e, CAPS, UP, 1200)
		send(e, CAPS, DOWN, 1300)
		helpers.assert_eq(strike(e, J, 1400), "105v / 105^")
		strike(e, THREE, 1500)
		local _, held = e:combination_hold({ layer = true })
		send(e, CAPS, UP, 1600)
		helpers.assert_eq(strike(e, J, 1700), "105v 105^ 105v 105^ 105v / 105^")
		strike(e, THREE, 1800)
		e:combination_release(held)
		send(e, CAPS, DOWN, 1900)
		helpers.assert_eq(strike(e, J, 2000), "105v / 105^")
	end)

	helpers.it("starts at once each, and after a stop", function()
		helpers.assert_eq(strike(on_layer(), J, 1100), "105v / 105^")
	end)
end

local function sequence_cases()
	helpers.it("lets go of each key of a sequence but the last", function()
		local e = on_layer()
		helpers.assert_eq({ send(e, L, DOWN, 1100), send(e, L, REPEAT, 1200), send(e, L, UP, 1300) },
			{ "107v 107^ 28v", "28r", "28^" })
		helpers.assert_eq({ send(e, N, DOWN, 1400), send(e, N, REPEAT, 1500), send(e, N, UP, 1600), next(e.key_refs) }, { "", "", "" })
	end)

	helpers.it("refuses a binding with nothing to send, saying so", function()
		local e = on_layer({ [J] = { chords = {} } })
		local ok, err = pcall(e.process, e, J, DOWN, 1100)
		helpers.assert_true(not ok and tostring(err):find("a navigation binding needs a final chord", 1, true) ~= nil, tostring(err))
	end)

	helpers.it("swallows Left Alt typing Backspace on another key's layer until it is released, without a tap", function()
		local e = Bench.engine({ caps_lock = LAYER, left_alt = { tap_action = "backspace", hold_layer = "nav",
			time_activation_seconds = 0.2 } }, { nav_layer = BINDINGS })
		send(e, CAPS, DOWN, 1000)
		helpers.assert_eq({ send(e, LALT, DOWN, 1100), send(e, LALT, REPEAT, 1150) }, { "", "" })
		local rows, tap = e:process(LALT, UP, 1200)
		helpers.assert_eq({ rows, tap, e.layer_depth, e.held[LALT] }, { {}, nil, 1 })
	end)
end

local function wrapped_cases()
	helpers.it("takes the Shift back from the first letter only, once, while others roll over it", function()
		local e = Bench.engine()
		e:arm_one_shot(1000, function() return true end)
		helpers.assert_eq({ send(e, 30, DOWN, 1100), send(e, 48, DOWN, 1110), send(e, 46, DOWN, 1120) }, { "42v 30v", "42^ 48v", "pass" })
		helpers.assert_eq({ send(e, 30, UP, 1130), send(e, 48, UP, 1140), send(e, 46, UP, 1150), next(e.key_refs) },
			{ "30^", "48^", "pass" })
	end)
end

helpers.describe("the layer's count (engine-layer-counts)", count_cases)
helpers.describe("the layer's sequences (engine-layer-counts)", sequence_cases)
helpers.describe("a letter shifted once (engine-layer-counts)", wrapped_cases)
