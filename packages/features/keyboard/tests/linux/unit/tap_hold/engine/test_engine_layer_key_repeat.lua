--- tests/unit/keyboard/tap_hold/engine/test_engine_layer_key_repeat.lua

--- ==============================================================================
--- MODULE: Repeat Of A Layer Key Another Keyboard Holds (Linux)
--- DESCRIPTION:
--- CapsLock held on one keyboard as its own hold and struck on another as the
--- layer's Backspace: the Backspace repeats for the keyboard that struck it.
--- ==============================================================================

local helpers = require("tests.helpers")

local Script = require("tests.unit.keyboard.tap_hold.engine.two_keyboards_script")

helpers.describe("the repeat of a layer key held elsewhere (engine-layer-key-repeat)", function()
	helpers.it("repeats the layer's key for the keyboard that struck it, and nothing for the hold", function()
		local keys = { caps_lock = { tap_action = "copy", hold_modifier = "ctrl", time_activation_seconds = 0.2 },
			left_alt = { tap_action = "backspace", hold_layer = "nav", time_activation_seconds = 0.2 } }
		local e = Script.engine(keys, { nav_layer = { [58] = { mods = {}, keys = { 14 } } } })
		Script.plays(e, [[
			a caps v 1000 = 29v
			a lalt v 1010 =
			b caps v 1020 = 14v
			b caps r 1520 = 14r
			a caps r 1530 =
			b caps r 1540 = 14r
			b caps ^ 1550 = 14^
			a caps ^ 1560 = 29^
			a lalt ^ 1570 =
		]])
		helpers.assert_eq({ next(e.key_refs), next(e.layer_keys), next(e.held) }, {})
	end)
end)
