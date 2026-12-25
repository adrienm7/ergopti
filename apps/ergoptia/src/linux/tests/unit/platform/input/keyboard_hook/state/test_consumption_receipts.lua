--- tests/unit/platform/input/keyboard_hook/state/test_consumption_receipts.lua

--- ==============================================================================
--- MODULE: What A Consumer May Answer For A Key
--- DESCRIPTION:
--- A consumer keeps a key from the application with `true`, or with a receipt
--- naming what its repeats, its release and a key held in its place do. A
--- receipt the hook does not understand in full keeps nothing: the key is the
--- user's and must reach the application.
--- ==============================================================================

local helpers = require("tests.helpers")
local Engine = require("tests.support.platform.input.keyboard_hook.keyboard_hook_state_engine")

local KEY_J, DOWN, REPEAT, UP = 36, 1, 2, 0
local PRESS = { { KEY_J, DOWN }, { KEY_J, REPEAT }, { KEY_J, UP } }
local FIRST_KEY, LAST_KEY = 1, 0x2FF

local function accept() return true end

--- Drives one held key whose consumer answers `receipt`.
--- @return string wire, table|nil stop
local function answer(receipt, callbacks)
	local wire, stop
	Engine.with_hook(function(hook)
		local selected = { onConsume = function() return receipt end }
		for name, callback in pairs(callbacks or {}) do selected[name] = callback end
		wire = Engine.drive(hook, PRESS, selected)
		stop = hook.last_stop()
	end)
	return wire, stop
end

helpers.describe("keyboard hook: a receipt that keeps a key", function()

	helpers.it("takes the whole press, its repeats and its release", function()
		helpers.assert_eq((answer(true)), "", "a plain yes")
		helpers.assert_eq((answer({ consume = true, repeat_callback = accept })), "")
		helpers.assert_eq((answer({ consume = true, repeat_callback = accept, release_callback = accept })), "")
	end)

	helpers.it("runs its callbacks once per repeat and once on the release", function()
		local log = {}
		local function logged(name) return function(detail) log[#log + 1] = name .. detail.value; return true end end
		answer({ consume = true, repeat_callback = logged("repeat"), release_callback = logged("release") })
		helpers.assert_eq(log, { "repeat2", "release0" })
	end)

	helpers.it("holds any key the kernel names in the press's place", function()
		for _, code in ipairs({ FIRST_KEY, LAST_KEY }) do
			helpers.assert_eq((answer({ consume = true, repeat_callback = accept, hold_code = code })),
				string.format("%d:1 %d:2 %d:0", code, code, code), "key " .. code)
		end
		local after = 0
		answer({ consume = true, repeat_callback = accept, hold_code = 18, after_hold = function() after = after + 1 end })
		helpers.assert_eq(after, 1, "told once the held key is down")
	end)

end)

helpers.describe("keyboard hook: a receipt that keeps nothing", function()

	helpers.it("leaves the key to the application whenever one field is wrong", function()
		local refused = {
			{ "no answer", nil },
			{ "a refusal", false },
			{ "a word", "consume" },
			{ "an empty receipt", {} },
			{ "no repeat callback", { consume = true } },
			{ "a repeat callback that is no function", { consume = true, repeat_callback = true } },
			{ "no consent", { repeat_callback = accept } },
			{ "a consent that is not true", { consume = 1, repeat_callback = accept } },
			{ "a metatable", setmetatable({ consume = true, repeat_callback = accept }, {}) },
			{ "a field nobody declared", { consume = true, repeat_callback = accept, hold = 18 } },
			{ "a release callback that is no function", { consume = true, repeat_callback = accept, release_callback = true } },
			{ "a held key before the first", { consume = true, repeat_callback = accept, hold_code = FIRST_KEY - 1 } },
			{ "a held key after the last", { consume = true, repeat_callback = accept, hold_code = LAST_KEY + 1 } },
			{ "a held key between two", { consume = true, repeat_callback = accept, hold_code = 18.5 } },
			{ "a held key's name", { consume = true, repeat_callback = accept, hold_code = "18" } },
			{ "a hold callback that is no function",
				{ consume = true, repeat_callback = accept, hold_code = 18, after_hold = true } },
			{ "a hold callback without its key", { consume = true, repeat_callback = accept, after_hold = accept } },
		}
		for _, case in ipairs(refused) do
			local wire, stop = answer(case[2])
			helpers.assert_eq(wire, "36:1 36:2 36:0", case[1])
			helpers.assert_eq(stop, nil, case[1] .. " does not end the capture")
		end
	end)

	helpers.it("gives the application a whole press when the consumer fails", function()
		local wire, stop = answer(nil, { onConsume = function() error("the consumer failed") end })
		helpers.assert_eq(wire, "36:1 36:0", "a press with its release, since the capture ends there")
		helpers.assert_eq(stop.deliberate, false)
		helpers.assert_contains(stop.detail, "key-consumption callback")
	end)

	helpers.it("still releases a key whose measured hold fails its reader", function()
		local wire = answer(nil, { onHold = function() error("the metrics failed") end })
		helpers.assert_eq(wire, "36:1 36:2 36:0")
	end)

end)

helpers.describe("keyboard hook: what a consumer is told of a key", function()

	helpers.it("is the character, the key and the modifiers at that press", function()
		local details = {}
		Engine.with_hook(function(hook)
			Engine.drive(hook, { { 54, DOWN }, { KEY_J, DOWN }, { KEY_J, UP }, { 54, UP }, { KEY_J, DOWN } }, {
				captureEvent = function(code, value)
					if code == KEY_J and value == DOWN then return "j", "dead_j" end
				end,
				physicalSource = false,
				onConsume = function(detail) details[#details + 1] = detail; return false end,
			})
		end)
		local first, second = details[1], details[2]
		helpers.assert_eq({ first.key, first.char, first.code, first.value }, { "dead_j", "j", KEY_J, DOWN })
		helpers.assert_eq(first.mods, { shift = true })
		helpers.assert_eq({ first.shift_side, first.prior_role }, { "right", "shift" })
		helpers.assert_eq(first.physical, false, "a virtual keyboard is not a hand")
		helpers.assert_eq(first.origin_generation, nil, "no inventory was published")
		helpers.assert_eq(second.mods, {})
		helpers.assert_eq({ second.shift_side, second.prior_role }, { nil, false }, "the key before was no modifier")
	end)

	helpers.it("falls back to the character when the layout names no key", function()
		local seen
		Engine.with_hook(function(hook)
			Engine.drive(hook, { { KEY_J, DOWN } }, {
				captureEvent = function() return "j" end,
				onConsume = function(detail) seen = detail end,
			})
		end)
		helpers.assert_eq({ seen.key, seen.physical }, { "j", true })
	end)

end)
