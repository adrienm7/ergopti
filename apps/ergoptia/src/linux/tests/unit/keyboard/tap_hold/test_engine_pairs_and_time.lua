--- tests/unit/keyboard/tap_hold/test_engine_pairs_and_time.lua

--- ==============================================================================
--- MODULE: Tap-Hold Pairs, Pointer And Time (Linux)
--- DESCRIPTION:
--- What a configured pair of keys may take from the engine and give back, what a
--- click or the wheel does to a hold, when a delayed hold goes down, and what
--- stopping the engine lifts.
--- ==============================================================================

local helpers = require("tests.helpers")

local Engine = require("tap_hold.engine.engine")

local UP, DOWN, REPEAT = 0, 1, 2
local CAPS, A, LALT, CTRL, RCTRL, SHIFT = 58, 30, 56, 29, 97, 42
local BTN_LEFT = 0x110

local function engine(keys, over)
	local options = { keys = keys or {}, tap_min_ms = 50, lone_tap_max_ms = 0, one_shot_timeout_ms = 2000,
		nav_layer = { [A] = { mods = {}, keys = { 105 } } },
		key_text = function() end, plan_text = function() end, one_shot_result = function() end }
	for name, value in pairs(over or {}) do options[name] = value end
	return Engine.new(options)
end

local function spell(rows)
	if rows == nil then return "pass" end
	local out = {}
	for _, row in ipairs(rows) do out[#out + 1] = row.code .. ({ [UP] = "^", [DOWN] = "v", [REPEAT] = "r" })[row.value] end
	return table.concat(out, " ")
end

local function send(e, code, value, at) return spell((e:process(code, value, at))) end

local HOLD = { tap_action = "copy", hold_modifier = "ctrl", time_activation_seconds = 0.2 }
local ROLL = { tap_action = "caps_lock", hold_modifier = "ctrl", time_activation_seconds = 0.2 }
local LAYER = { tap_action = "copy", hold_layer = "nav", time_activation_seconds = 0.2 }

local function pair_cases()
	helpers.it("offers a key to a pair only while the engine holds nothing that would read it", function()
		helpers.assert_eq(engine({ caps_lock = HOLD }):combination_first_available(CAPS), true)
		helpers.assert_eq(engine({}):combination_first_available(A), true)
		for _, field in ipairs({ "dance_active", "undecided", "one_shot_until", "sticky" }) do
			local e = engine()
			e[field] = 1
			helpers.assert_eq(e:combination_first_available(A), false, field)
		end
		for _, field in ipairs({ "held", "native_keys", "instant_down", "layer_keys" }) do
			local e = engine()
			e[field][A] = true
			helpers.assert_eq(e:combination_first_available(A), false, field)
		end
		local layer = engine()
		layer.layer_depth = 1
		helpers.assert_eq(layer:combination_first_available(A), false)
	end)

	helpers.it("leaves a key that fires at once, or is itself under the keys held, to the engine", function()
		helpers.assert_eq(engine({ caps_lock = { tap_action = "copy" } }):combination_first_available(CAPS), false)
		local at_down = engine({ caps_lock = HOLD })
		at_down.by_code[CAPS].tap_at_down = true
		helpers.assert_eq(at_down:combination_first_available(CAPS), false)
		local tab = engine({ tab = { tap_action = "copy", hold_modifier = "alt" } })
		helpers.assert_eq(tab:combination_first_available(15), true)
		send(tab, CTRL, DOWN, 1000)
		helpers.assert_eq(tab:combination_first_available(15), false)
		local partner = engine({ left_alt = { tap_action = "one_shot_shift" } })
		partner.by_code[LALT].instant, partner.by_code[LALT].tap_at_down = nil, nil
		helpers.assert_eq(partner:combination_first_available(LALT), true)
		send(partner, RCTRL, DOWN, 1000)
		helpers.assert_eq(partner:combination_first_available(LALT), false)
	end)

	helpers.it("holds and releases a pair's modifiers and layer beside the engine's", function()
		local e = engine({ caps_lock = HOLD })
		local rows, state = e:combination_hold({ mods = { CTRL, SHIFT }, layer = true })
		helpers.assert_eq({ spell(rows), e.layer_depth }, { "29v 42v", 1 })
		helpers.assert_eq(send(e, CAPS, DOWN, 1000), "pass", "on the layer the key is itself")
		send(e, CAPS, UP, 1100)
		helpers.assert_eq({ spell(e:combination_release(state)), e.layer_depth, next(e.key_refs) }, { "42^ 29^", 0 })
		helpers.assert_eq({ spell(e:combination_release(state)), e.layer_depth }, { "", 0 })
		local bare, none = e:combination_hold({})
		helpers.assert_eq({ spell(bare), e.layer_depth, spell(e:combination_release(none)) }, { "", 0, "" })
	end)

	helpers.it("lifts a held key's modifiers for a pair and gives them back", function()
		local e = engine({ caps_lock = { tap_action = "copy", hold_modifier = "ctrl+shift", time_activation_seconds = 0.2 } })
		send(e, CAPS, DOWN, 1000)
		local rows, frame = e:combination_lift(CAPS)
		helpers.assert_eq({ spell(rows), next(e.key_refs) }, { "42^ 29^" })
		helpers.assert_eq(spell(e:combination_restore(frame)), "29v 42v")
		helpers.assert_eq(send(e, CAPS, UP, 1100), "42^ 29^", "used in a pair: no tap")
		helpers.assert_eq(spell(e:combination_restore(frame)), "", "its key is up")
		helpers.assert_eq({ spell(e:combination_restore(nil)), next(e.key_refs) }, { "" })
		local layered = engine({ caps_lock = LAYER })
		send(layered, CAPS, DOWN, 1000)
		local _, lent = layered:combination_lift(CAPS)
		helpers.assert_eq(layered.layer_depth, 0)
		layered:combination_restore(lent)
		helpers.assert_eq(layered.layer_depth, 1)
		send(layered, CAPS, UP, 1100)
		helpers.assert_eq(layered.layer_depth, 0)
	end)

	helpers.it("lifts nothing from a key that is not held or not decided", function()
		local e = engine({ caps_lock = ROLL }, { roll_keys = { "caps_lock" } })
		helpers.assert_eq({ spell((e:combination_lift(CAPS))), select(2, e:combination_lift(CAPS)) }, { "" })
		send(e, CAPS, DOWN, 1000)
		helpers.assert_eq({ spell((e:combination_lift(CAPS))), e.held[CAPS].cancelled }, { "", false })
	end)
end

local function pointer_cases()
	helpers.it("takes the pointer only for a layer that binds it, and while a bound button is down", function()
		local keys = { caps_lock = LAYER }
		local plain = engine(keys)
		send(plain, CAPS, DOWN, 1000)
		helpers.assert_eq(plain:pointer_bound(), false)
		local click = engine(keys, { nav_layer = { [BTN_LEFT] = { mods = {}, keys = { 105 } } } })
		helpers.assert_eq(click:pointer_bound(), false, "the layer is off")
		send(click, CAPS, DOWN, 1000)
		helpers.assert_eq(click:pointer_bound(), true)
		helpers.assert_eq(spell(click:button(BTN_LEFT, DOWN)), "105v")
		send(click, CAPS, UP, 1100)
		helpers.assert_eq({ click.layer_depth, click:pointer_bound() }, { 0, true })
		helpers.assert_eq(spell(click:button(BTN_LEFT, REPEAT)), "")
		helpers.assert_eq({ spell(click:button(BTN_LEFT, UP)), click:pointer_bound() }, { "105^", false })
		helpers.assert_eq({ click:button(BTN_LEFT, DOWN), click:button(BTN_LEFT, UP) }, {})
	end)

	helpers.it("answers a button and a wheel notch only on the held layer", function()
		local Input = require("platform.input.event")
		local up = Input.wheel_layer_code("vertical", 1)
		local e = engine({ caps_lock = LAYER }, { nav_layer = { [up] = { mods = {}, keys = { 115 } } } })
		helpers.assert_eq({ e:wheel("vertical", 1), e:wheel_binding("vertical", 1), e:button(BTN_LEFT, DOWN) }, {})
		send(e, CAPS, DOWN, 1000)
		helpers.assert_eq(e:pointer_bound(), true)
		helpers.assert_eq(spell(e:wheel("vertical", 1)), "115v 115^")
		helpers.assert_eq({ e:wheel("vertical", -1), e:wheel_binding("vertical", -1), e:button(BTN_LEFT, DOWN) }, {})
	end)

	helpers.it("makes a hold of a key clicked over, so it types no tap", function()
		for _, roll in ipairs({ {}, { "caps_lock" } }) do
			local e = engine({ caps_lock = ROLL }, { roll_keys = roll })
			send(e, CAPS, DOWN, 1000)
			e:activity()
			local rows, tap = e:process(CAPS, UP, 1100)
			helpers.assert_eq({ tap, e.held[CAPS] }, {}, spell(rows))
		end
	end)
end

local function time_cases()
	local DELAYED = { tap_action = "one_shot_shift", hold_modifier = "ctrl", time_activation_seconds = 0.2 }

	helpers.it("presses a delayed hold past its threshold only, once, and names its key", function()
		local e = engine({ right_ctrl = DELAYED })
		e.by_code[RCTRL].hold_past_threshold = true
		helpers.assert_eq(send(e, RCTRL, DOWN, 1000), "")
		helpers.assert_eq(e:tick(1200), {})
		local rows = e:tick(1201)
		helpers.assert_eq({ spell(rows), rows[1].owner }, { "97v", RCTRL })
		helpers.assert_eq(e:tick(1300), {})
		helpers.assert_eq(send(e, RCTRL, UP, 1400), "97^")
	end)

	helpers.it("presses no delayed hold once its key is up, however late the clock runs", function()
		local e = engine({ right_ctrl = DELAYED, caps_lock = HOLD }, { roll_keys = {} })
		e.by_code[RCTRL].hold_past_threshold = true
		send(e, RCTRL, DOWN, 1000)
		send(e, RCTRL, UP, 1100)
		helpers.assert_eq({ e:tick(5000), next(e.key_refs) }, { {} })
		local roll = engine({ caps_lock = { tap_action = "caps_lock", hold_modifier = "ctrl", time_activation_seconds = 0.2 } },
			{ roll_keys = { "caps_lock" } })
		send(roll, CAPS, DOWN, 1000)
		send(roll, CAPS, UP, 1100)
		helpers.assert_eq({ roll:tick(5000), roll.undecided, next(roll.key_refs) }, { {} })
	end)

	helpers.it("keeps one modifier down for two overlapping holds, whichever is let go first", function()
		for _, order in ipairs({ { CAPS, LALT }, { LALT, CAPS } }) do
			local e = engine({ caps_lock = HOLD, left_alt = HOLD })
			helpers.assert_eq({ send(e, CAPS, DOWN, 1000), send(e, LALT, DOWN, 1010) }, { "29v", "" })
			helpers.assert_eq({ send(e, order[1], UP, 1500), send(e, order[2], UP, 1510) }, { "", "29^" })
			helpers.assert_eq(next(e.key_refs), nil)
		end
	end)

	helpers.it("lifts every key it holds on stopping, the last pressed first, and starts clean", function()
		local e = engine({ caps_lock = HOLD, left_alt = LAYER })
		send(e, CAPS, DOWN, 1000)
		e:combination_hold({ mods = { SHIFT } })
		send(e, LALT, DOWN, 1010)
		send(e, A, DOWN, 1020)
		e:arm_sticky(1030, { CTRL })
		helpers.assert_eq(spell(e:release_all()), "105^ 42^ 29^")
		helpers.assert_eq({ e.layer_depth, e.repeat_count, e.sticky, e.undecided, next(e.held), next(e.key_refs),
			next(e.layer_keys), next(e.physical_down) }, { 0, 1 })
		helpers.assert_eq(spell(e:release_all()), "")
		helpers.assert_eq(send(e, A, DOWN, 2000), "pass")
	end)

	helpers.it("leaves down what the hand holds when it stops", function()
		local e = engine({ caps_lock = HOLD })
		send(e, CAPS, DOWN, 1000)
		send(e, CTRL, DOWN, 1010)
		helpers.assert_eq(spell(e:release_all()), "")
		helpers.assert_eq({ next(e.key_refs), #e:take_custody() > 0 }, { nil, true })
		helpers.assert_eq(e:take_custody(), {})
	end)
end

helpers.describe("tap-hold pairs (engine-pairs-time)", pair_cases)
helpers.describe("tap-hold pointer (engine-pairs-time)", pointer_cases)
helpers.describe("tap-hold time and stop (engine-pairs-time)", time_cases)
