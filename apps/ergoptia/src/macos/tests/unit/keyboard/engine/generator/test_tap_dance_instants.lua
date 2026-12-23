--- tests/unit/keyboard/engine/generator/test_tap_dance_instants.lua

--- ==============================================================================
--- MODULE: The Instants Of The macOS Tap Dance
--- DESCRIPTION:
--- What Karabiner decides at another instant than the shared machine, or by its
--- own means: when a pending tap runs, what a held press holds, and how the keys
--- around the dance order with it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.tap_dance_rig")
local FIELDS = require("keyboard.engine.runtime.defaults").tap_dance_fields
local engine_of, typed, release, tap, TERM_MS = Rig.engine_of, Rig.typed, Rig.release, Rig.tap, Rig.TERM_MS

local DOUBLE, AFTER_ONE = FIELDS.taps[2], FIELDS.holds[2]
local SHIFT = { tap = "tap_1", hold = "hold_1", [DOUBLE] = "tap_2", [AFTER_ONE] = "hold_1" }

helpers.describe("the instants of the macOS tap dance", function()
	helpers.it("tap-dance-instants a lone tap runs two terms after its key-down, never before", function()
		local engine = engine_of({ left_shift = SHIFT }, { "left_shift" })
		tap(engine, "left_shift", 80)
		engine:advance(2 * TERM_MS - 80 - 1)
		helpers.assert_eq(typed(engine), {})
		engine:advance(1)
		helpers.assert_eq(typed(engine), { "1" })
	end)

	helpers.it("tap-dance-instants a tap the next ones supersede runs at its release (tap-dance-early)", function()
		local config = { tap = "copy", hold = "hold_1", [DOUBLE] = "cut", [AFTER_ONE] = "hold_1" }
		local engine = engine_of({ left_shift = config }, { "left_shift" })
		tap(engine, "left_shift", 80)
		helpers.assert_eq(typed(engine), { "1" }, "Copy waits for nothing")
		engine:advance(60)
		tap(engine, "left_shift", 60)
		helpers.assert_eq(typed(engine), { "1", "2" }, "and Cut runs at the second release")
		engine:advance(10 * TERM_MS)
		helpers.assert_eq(typed(engine), { "1", "2" })
		-- A slot that does not supersede it makes the first tap wait again.
		engine = engine_of({ left_shift = { tap = "copy", hold = "hold_1", [DOUBLE] = "cut", [AFTER_ONE] = "hold_1",
			[FIELDS.taps[3]] = "tap_3" } }, { "left_shift" })
		tap(engine, "left_shift", 80)
		helpers.assert_eq(typed(engine), {})
		engine = engine_of({ left_shift = { tap = "copy", hold = "hold_1", [DOUBLE] = "cut", [AFTER_ONE] = "hold_2" } },
			{ "left_shift" })
		tap(engine, "left_shift", 80)
		helpers.assert_eq(typed(engine), {}, "nor does another hold after it")
	end)

	helpers.it("tap-dance-instants a second press counts for one term after the release, and not later", function()
		local engine = engine_of({ left_shift = SHIFT }, { "left_shift" })
		tap(engine, "left_shift", 100)
		engine:advance(TERM_MS)
		tap(engine, "left_shift", 60)
		engine:advance(10 * TERM_MS)
		helpers.assert_eq(typed(engine), { "2" })
		engine:clear()
		tap(engine, "left_shift", 100)
		engine:advance(TERM_MS + 1)
		tap(engine, "left_shift", 60)
		engine:advance(10 * TERM_MS)
		helpers.assert_eq(typed(engine), { "1", "1" }, "two lone taps, neither lost")
	end)
end)

helpers.describe("the instants of a hold of the macOS tap dance", function()
	helpers.it("tap-dance-instants Shift is down from the key-down, on both presses", function()
		local engine = engine_of({ left_shift = SHIFT }, { "left_shift" })
		engine:down("left_shift")
		helpers.assert_eq(engine:pressed(), { left_shift = true })
		engine:down("a")
		engine:up("a", true)
		engine:up("left_shift", false)
		engine:advance(10 * TERM_MS)
		helpers.assert_eq(typed(engine), { "a+left_shift" }, "Shift typing a capital taps nothing")
		helpers.assert_eq(engine:pressed(), {})
	end)

	helpers.it("tap-dance-instants a tap then Shift and a letter runs the tap, bare, before the letter", function()
		local engine = engine_of({ left_shift = SHIFT }, { "left_shift" })
		tap(engine, "left_shift", 80)
		engine:advance(60)
		engine:down("left_shift")
		engine:advance(50)
		engine:down("a")
		helpers.assert_eq(typed(engine), { "1", "a+left_shift" })
	end)

	helpers.it("tap-dance-instants a press alone just inside the lone tap window still taps once", function()
		local engine = engine_of({ left_shift = SHIFT }, { "left_shift" }, 500)
		tap(engine, "left_shift", 499)
		engine:advance(10 * TERM_MS)
		helpers.assert_eq(typed(engine), { "1" })
	end)

	helpers.it("tap-dance-instants a press without a hold ends the dance on its timer", function()
		local engine = engine_of({ caps_lock = { tap = "tap_1", hold = "none", [DOUBLE] = "tap_2" } }, { "caps_lock" })
		local taken = engine:down("caps_lock")
		engine:advance(2 * TERM_MS)
		helpers.assert_eq(typed(engine), { "1" }, "the machine waits for the release; Karabiner has one timer")
		release(engine, "caps_lock", taken, 2 * TERM_MS)
		engine:advance(10 * TERM_MS)
		helpers.assert_eq(typed(engine), { "1" })
	end)
end)

helpers.describe("the instants of the other keys of the macOS tap dance", function()
	helpers.it("tap-dance-instants a deletion key repeats while it is held", function()
		local engine = engine_of({ delete_or_backspace = { tap = "tap_1", hold = "none", [DOUBLE] = "tap_2" } },
			{ "delete_or_backspace" })
		engine:down("delete_or_backspace")
		helpers.assert_eq(engine:held(), { ["1"] = true })
		helpers.assert_eq(typed(engine), { "1" })
	end)

	helpers.it("tap-dance-instants a key ruled before the dance key types after its pending tap", function()
		local engine = engine_of({ escape = { tap = "escape_tap", hold = "none" }, left_shift = SHIFT },
			{ "escape", "left_shift" })
		tap(engine, "left_shift", 80)
		engine:down("escape")
		helpers.assert_eq(typed(engine), { "1", "escape" })
	end)

	helpers.it("tap-dance-instants a modifier key given only a double tap stays that modifier", function()
		local engine = engine_of({ left_shift = { tap = "none", hold = "none", [DOUBLE] = "tap_2" } }, { "left_shift" })
		engine:down("left_shift")
		engine:down("a")
		helpers.assert_eq(typed(engine), { "a+left_shift" })
		engine:up("a", true)
		engine:up("left_shift", false)
		tap(engine, "left_shift", 60)
		engine:advance(60)
		tap(engine, "left_shift", 60)
		engine:advance(10 * TERM_MS)
		helpers.assert_eq(typed(engine), { "a+left_shift", "2" })
	end)

	helpers.it("tap-dance-instants a pair struck under the key is its use: no tap of it follows", function()
		local engine = engine_of({ caps_lock = { tap = "tap_1", hold = "hold_2", [DOUBLE] = "tap_2", [AFTER_ONE] = "hold_2" } },
			{ "caps_lock", "escape" }, nil, { "caps_lock", "escape", tap = "tap_4" })
		engine:down("caps_lock")
		engine:advance(60)
		engine:down("escape")
		engine:advance(60)
		engine:up("escape", true)
		engine:advance(60)
		engine:up("caps_lock", true)
		engine:advance(10 * TERM_MS)
		helpers.assert_eq(typed(engine), { "4" })
		helpers.assert_eq(engine:pressed(), {})
	end)

	helpers.it("tap-dance-instants a layer held after a tap is released with its key", function()
		local engine = engine_of({ caps_lock = { tap = "tap_1", hold = "hold_1", [AFTER_ONE] = "layer" } }, { "caps_lock" })
		tap(engine, "caps_lock", 60)
		engine:advance(60)
		local layer = require("keyboard.adapters.karabiner.lease_contract").runtime_variable_name("layer_active", Rig.TOKEN)
		engine:down("caps_lock")
		helpers.assert_eq(engine:variable(layer), 1)
		engine:advance(3 * TERM_MS)
		engine:up("caps_lock", false)
		helpers.assert_eq(engine:variable(layer), 0)
		engine:advance(10 * TERM_MS)
		helpers.assert_eq(typed(engine), {})
	end)
end)
