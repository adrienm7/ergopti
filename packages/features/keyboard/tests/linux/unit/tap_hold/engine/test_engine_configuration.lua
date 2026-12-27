--- tests/unit/keyboard/tap_hold/engine/test_engine_configuration.lua

--- ==============================================================================
--- MODULE: What A Tap-Hold Engine Is Built From (Linux)
--- DESCRIPTION:
--- The options an engine refuses and the ones it does without, the kernel code
--- of every key it can remap, and what each key action types.
--- ==============================================================================

local helpers = require("tests.helpers")

local Engine = require("tap_hold.engine.engine")
local Bench = require("tests.unit.keyboard.tap_hold.engine.engine_bench")
local engine, send = Bench.engine, Bench.send

local UP, DOWN = Bench.UP, Bench.DOWN
local CAPS, CTRL, A = 58, 29, 30

-- linux/input-event-codes.h.
local KERNEL = { escape = 1, tab = 15, caps_lock = 58, left_shift = 42, left_ctrl = 29, win = 125, left_alt = 56,
	space = 57, alt_gr = 100, right_ctrl = 97, right_shift = 54, enter = 28, backspace = 14, delete = 111, context_menu = 127 }

local function refusal(options)
	local ok, err = pcall(function() Engine.new(options) end)
	helpers.assert_eq(ok, false)
	return tostring(err)
end

local function option_cases()
	helpers.it("refuses a layer that is no table, naming the caller", function()
		for _, bad in ipairs({ 3, "nav" }) do
			local err = refusal({ tap_min_ms = 50, nav_layer = bad })
			helpers.assert_true(err:find("test_engine_configuration%.lua:%d+: nav_layer must be a table of compiled navigation bindings$")
				~= nil, err)
		end
	end)

	helpers.it("requires the minimum tap duration, whatever it is given", function()
		for _, options in ipairs({ {}, "nothing", { tap_min_ms = "soon" } }) do
			local err = refusal(options)
			helpers.assert_true(err:find("tap_min_ms is required", 1, true) ~= nil, err)
		end
	end)

	helpers.it("does without a layer, typing keys, partners and keys", function()
		local e = engine({ left_alt = { tap_action = "copy", hold_layer = "nav" } }, { roll_keys = "space" })
		send(e, 56, DOWN, 1000)
		helpers.assert_eq({ send(e, A, DOWN, 1010), e:handles(A), e:handles(A, "p"), e:handles(56), e:handles(56, "p") },
			{ "pass", false, false, true, true })
	end)

	helpers.it("runs a key pair's shortcut, never the tap, when no switch says otherwise", function()
		local keys = { left_shift = { tap_action = "copy", hold_modifier = "shift", time_activation_seconds = 0.2 } }
		local function tap_under_ctrl(over)
			local e = engine(keys, over)
			send(e, CTRL, DOWN, 900)
			e:process(42, DOWN, 1000)
			return (select(2, e:process(42, UP, 1100)))
		end
		helpers.assert_eq(tap_under_ctrl({ release_partners = { [42] = { CTRL } } }), nil)
		helpers.assert_eq(tap_under_ctrl({ release_partners = { [42] = { CTRL } }, partners_live = function() return false end }), "copy")
		helpers.assert_eq(tap_under_ctrl(nil), "copy")
	end)

	helpers.it("handles a key set apart on the keyboard that sets it apart, dance or not", function()
		local own = { KeyA = { evdev = A, typing = true, binding = "pad__KeyA", config = { tap_action = "copy" } } }
		local e = engine({}, { keyboards = { pad = { keys = own } }, keyboard_of = function(source) return source == "p" and "pad" or nil end,
			held_modifiers = function() return {} end })
		helpers.assert_eq({ e:handles(A, "p"), e:handles(A, "other"), e:handles(A), e:handles(48, "p") }, { true, false, false, false })
		helpers.assert_true(e:key_code(A, "p") ~= A)
		local dance = engine({ caps_lock = { tap_action_2 = "copy" } },
			{ tap_dance_fields = require("tap_hold.engine.loader").tap_dance_fields() })
		helpers.assert_eq({ dance:handles(CAPS), dance:handles(A) }, { true, false })
	end)
end

local function key_cases()
	helpers.it("knows every key of the keyboard by the kernel's code", function()
		helpers.assert_eq(Engine.KEY_CODES, KERNEL)
		for id, code in pairs(KERNEL) do
			local e = engine({ [id] = { tap_action = "copy", hold_modifier = "shift" } })
			helpers.assert_eq({ e:handles(code), next(e.by_code, next(e.by_code)) }, { true }, id)
		end
	end)

	helpers.it("types each key action's own key", function()
		for id, code in pairs({ enter = 28, tab = 15, backspace = 14, escape = 1, delete = 111, space = 57, caps_lock = 58 }) do
			local e = engine({ context_menu = { tap_action = id } })
			helpers.assert_eq(send(e, 127, DOWN, 1000), code .. "v " .. code .. "^", id)
		end
	end)

	helpers.it("leaves the keys of shortcuts themselves under a held modifier, and no other", function()
		local native = { escape = true, backspace = true, tab = true, enter = true, space = true, delete = true, context_menu = true }
		for id, code in pairs(KERNEL) do
			if code ~= CTRL then
				local e = engine({ [id] = { tap_action = "copy", hold_modifier = "win", time_activation_seconds = 0.2 } })
				send(e, CTRL, DOWN, 900)
				helpers.assert_eq({ send(e, code, DOWN, 1000), send(e, code, UP, 1500) ~= "pass" },
					{ native[id] and "pass" or "125v", not native[id] }, id)
			end
		end
	end)
end

helpers.describe("a tap-hold engine's options (engine-configuration)", option_cases)
helpers.describe("a tap-hold engine's keys (engine-configuration)", key_cases)
