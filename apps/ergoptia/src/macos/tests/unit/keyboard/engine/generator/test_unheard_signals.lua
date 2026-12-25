--- tests/unit/keyboard/engine/generator/test_unheard_signals.lua

--- ==============================================================================
--- MODULE: Rules Without Listening Event Taps
--- DESCRIPTION:
--- The remap rules send reserved keys to the driver: F20 and F19 around the
--- navigation layer and for tagged controls, the menu key before a tap-hold's
--- Ctrl, Cmd or Option. The keymap event tap deletes them before an application
--- sees them. The remap engine now runs before the Accessibility permission is
--- granted, when no event tap does: these check that the rules then send none,
--- lose nothing else, and keep the one-shot Shift through Karabiner itself
--- (boot-without-accessibility).
--- ==============================================================================

local helpers = require("tests.helpers")
local Real    = require("tests.support.generator_real_rules")

--- The deployed rules of a state using every kind of signal.
--- @param heard boolean|nil state.control_signals_heard.
--- @return table rules, table legacy
local function build(heard)
	return Real.rules(function(state)
		state.tap_holds_enabled = true
		state.control_signals_heard = heard
		state.tap_hold_config.spacebar = { tap = "none", hold = "layer" }
		state.tap_hold_config.left_shift = { tap = "sticky_shift", hold = "none" }
		state.tap_hold_config.caps_lock = { tap = "none", hold = "ctrl" }
	end)
end

--- Counts the output events of a rule graph that answer a question.
--- @param node any Rules, a manipulator or an output list.
--- @param matches function fn(event) -> boolean
--- @return integer count
local function count(node, matches)
	if type(node) ~= "table" then return 0 end
	local total = matches(node) and 1 or 0
	for key, child in pairs(node) do
		-- `from` and the conditions send nothing.
		if key ~= "from" and key ~= "conditions" then total = total + count(child, matches) end
	end
	return total
end

local function is_signal(event)
	return event.key_code == "f19" or event.key_code == "f20"
		or (event.key_code == "application" and event["repeat"] == false)
end

local function turns_layer_on(event)
	local variable = event.set_variable
	return type(variable) == "table" and variable.value == 1
		and tostring(variable.name):find("layer_active", 1, true) ~= nil
end

local function holds_shift(event)
	return type(event.sticky_modifier) == "table" and event.sticky_modifier.left_shift == "toggle"
end

local function has_empty_output(event)
	return type(event.to) == "table" and next(event.to) == nil
end

helpers.describe("remap rules without listening event taps (boot-without-accessibility)", function()
	local heard, heard_legacy = build(nil)
	local unheard, unheard_legacy = build(false)

	helpers.it("send no reserved key to the application in front", function()
		helpers.assert_true(count(heard, is_signal) > 0, "the fixture must send signals while they are heard")
		helpers.assert_eq(count(unheard, is_signal), 0)
	end)

	helpers.it("keep the navigation layer and every other rule", function()
		helpers.assert_eq(#unheard, #heard)
		helpers.assert_true(count(unheard, turns_layer_on) > 0, "a key still turns the layer on")
		helpers.assert_eq(count(unheard, has_empty_output), count(heard, has_empty_output),
			"an output left empty is removed, not encoded as an object")
	end)

	helpers.it("keep the one-shot Shift, held by Karabiner itself", function()
		helpers.assert_eq(count(heard, holds_shift), 0, "heard, the driver holds it")
		helpers.assert_true(count(unheard, holds_shift) > 0)
	end)

	helpers.it("prove an older release's block exactly as before", function()
		helpers.assert_true(require("core.text.engine.table_util").deep_equal(unheard_legacy, heard_legacy))
	end)
end)
