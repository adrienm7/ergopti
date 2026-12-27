--- tests/unit/keyboard/tap_hold/engine/test_engine_dance_layers.lua

--- ==============================================================================
--- MODULE: Tap-Dance Keys That Hold The Navigation Layer (Linux)
--- DESCRIPTION:
--- A key that dances and also holds the layer: the layer comes with every hold
--- of its own count, stays while a pair still holds it, and a Backspace is
--- never typed for a Left Alt let go under CapsLock.
--- ==============================================================================

local helpers = require("tests.helpers")

local Engine = require("tap_hold.engine.engine")
local trail = require("tests.support.keyboard.engine.tap_hold_engine_fixture").trail

local LALT, CAPS, KEY_J = 56, 58, 36
-- What the shipped layer binds to J: Ctrl+Left.
local ON_LAYER = "29↓ 105↓ 105↑ 29↑"

--- An engine whose keys decide at 200 ms, with the shipped layer.
local function engine(keys)
	for _, key in pairs(keys) do key.time_activation_seconds = 0.2 end
	return Engine.new({ keys = keys, tap_min_ms = 50, lone_tap_max_ms = 0, one_shot_timeout_ms = 2000,
		tap_dance_fields = require("tap_hold.engine.loader").tap_dance_fields(),
		nav_layer = require("tests.support.nav_layer_fixture").recommended() })
end

--- What J types now: the layer's chord, or nothing of the engine's.
local function typed_by_j(e, at)
	local down, up = e:process(KEY_J, 1, at), e:process(KEY_J, 0, at + 10)
	return trail(down) .. (up and #up > 0 and " " .. trail(up) or "")
end

helpers.describe("tap dance: a key that also holds the layer (dance-layers)", function()
	helpers.it("enters the layer on its next hold, after a hold of another count", function()
		local e = engine({ left_alt = { tap_action = "copy", hold_layer = "nav", hold_after_taps_1 = "ctrl" } })
		e:process(LALT, 1, 1000) e:process(LALT, 0, 1080)
		helpers.assert_eq(trail(e:process(LALT, 1, 1150)), "29↓", "tapped, then held: Ctrl")
		e:tick(1500)
		helpers.assert_eq(trail(e:process(LALT, 0, 1600)), "29↑")
		e:process(LALT, 1, 3000)
		e:tick(3300)
		helpers.assert_eq(typed_by_j(e, 3310), ON_LAYER, "held alone: the layer")
		e:process(LALT, 0, 3400)
		helpers.assert_eq(typed_by_j(e, 3500), "", "let go: J is itself")
	end)

	helpers.it("types no Backspace for a Left Alt let go while CapsLock is down", function()
		local e = engine({ left_alt = { tap_action = "backspace", hold_layer = "nav", tap_action_2 = "cut" } })
		local function tapped(at)
			e:process(LALT, 1, at)
			return trail(e:process(LALT, 0, at + 80)) .. trail(e:tick(at + 500))
		end
		helpers.assert_eq(tapped(1000), "14↓ 14↑", "alone, it is a Backspace")
		e:process(CAPS, 1, 2000)
		helpers.assert_eq(tapped(2100), "")
		e:process(CAPS, 0, 3000)
		helpers.assert_eq(tapped(4000), "14↓ 14↑")
	end)

	helpers.it("leaves the layer to a pair that holds it when it comes up lent", function()
		local e = engine({ left_alt = { tap_action = "copy", hold_layer = "nav", tap_action_2 = "cut" } })
		e:process(LALT, 1, 1000)
		e:tick(1300)
		local _, frame = e:combination_lift(LALT)
		helpers.assert_eq(typed_by_j(e, 1400), "", "lent: the layer went with it")
		local _, pair = e:combination_hold({ layer = "nav" })
		e:process(LALT, 0, 1800)
		e:combination_restore(frame)
		helpers.assert_eq(typed_by_j(e, 1900), ON_LAYER, "the pair still holds the layer")
		e:combination_release(pair)
		helpers.assert_eq(typed_by_j(e, 2100), "")
	end)
end)
