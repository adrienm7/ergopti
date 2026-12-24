--- _shared/tests/lua/keyboard/tap_hold_keyboards_contract.lua

--- ==============================================================================
--- MODULE: Keyboards Set Apart (shared contract)
--- DESCRIPTION:
--- The names and the tables of tap_hold.engine.keyboards, run by the macOS and
--- Linux suites.
--- ==============================================================================

local M = {}

local function is_table(value)
	if type(value) ~= "table" then return false end
	for key in pairs(value) do if type(key) ~= "string" then return false end end
	return true
end

--- Registers the cases.
--- @param helpers table The suite's helpers.
function M.register(helpers)
	local Keyboards = require("tap_hold.engine.keyboards")

	local function read(document)
		local reported = {}
		local keyboards = Keyboards.read(document, is_table, function(path) reported[#reported + 1] = table.concat(path, ".") end)
		table.sort(reported)
		return keyboards, reported
	end

	helpers.describe("keyboards set apart: names (keyboards-names)", function()
		helpers.it("names a keyboard by its model", function()
			helpers.assert_eq(Keyboards.model_id(0x046d, 0xc31c), "046d_c31c")
			helpers.assert_eq(Keyboards.model_id(0, 0), nil, "a device without an identity has no name")
			helpers.assert_eq(Keyboards.model_id(nil, 1), nil)
			for id, known in pairs({ ["046d_c31c"] = true, built_in = true, ["046D_C31C"] = false, ["46d_c31c"] = false, desk = false }) do
				helpers.assert_eq(Keyboards.is_keyboard_id(id), known, id)
			end
		end)

		helpers.it("names a key by its physical code, and a chord by its modifiers in order", function()
			for name, known in pairs({ KeyA = true, F13 = true, CapsLock = true, usage_0007_006a = true, caps_lock = false,
				usage_7_6a = false, ["Key A"] = false }) do
				helpers.assert_eq(Keyboards.is_key(name), known, name)
			end
			helpers.assert_eq(Keyboards.parse_chord("ctrl_shift_KeyA"), { mods = { ctrl = true, shift = true }, code = "KeyA" })
			for _, name in ipairs({ "KeyA", "shift_ctrl_KeyA", "ctrl_", "ctrl_caps_lock" }) do
				helpers.assert_eq(Keyboards.parse_chord(name), nil, name)
			end
		end)

		helpers.it("gives an action a binding that names its keyboard", function()
			local binding = Keyboards.binding("046d_c31c", "ctrl_KeyA")
			helpers.assert_eq(binding, "tap_hold__046d_c31c__ctrl_KeyA")
			local keyboard, key = Keyboards.parse_binding(binding)
			helpers.assert_eq({ keyboard, key }, { "046d_c31c", "ctrl_KeyA" })
			for _, other in ipairs({ "tap_hold__caps_lock", "tap_hold", "keyboard__ctrl_k", "tap_hold__desk__KeyA" }) do
				helpers.assert_eq(Keyboards.parse_binding(other), nil, other)
			end
		end)
	end)

	helpers.describe("keyboards set apart: tables (keyboards-tables)", function()
		helpers.it("answers nil for a file that sets none apart", function()
			for _, document in ipairs({ {}, { tap_hold = { keys = {} } }, { keyboards = {} } }) do
				local keyboards, reported = read(document)
				helpers.assert_eq(keyboards, nil)
				helpers.assert_eq(reported, {})
			end
		end)

		helpers.it("reads every key and chord", function()
			local keyboards, reported = read({ keyboards = { built_in = { name = "Mine", keys = { KeyA = { tap_action = "copy" } },
				chords = { ctrl_KeyA = "cut" } } } })
			helpers.assert_eq(keyboards, { built_in = { name = "Mine", keys = { KeyA = { tap_action = "copy" } }, chords = { ctrl_KeyA = "cut" } } })
			helpers.assert_eq(reported, {})
		end)

		helpers.it("reports what it cannot read and keeps the rest", function()
			local keyboards, reported = read({ keyboards = { desk = {}, ["046d_c31c"] = { name = 3, colour = "red",
				keys = { caps_lock = {}, Tab = "copy", KeyA = { tap_action = "copy" } }, chords = { KeyB = "cut", ctrl_KeyB = "" } } } })
			helpers.assert_eq(keyboards, { ["046d_c31c"] = { keys = { KeyA = { tap_action = "copy" } }, chords = {} } })
			local at = "keyboards.046d_c31c."
			helpers.assert_eq(reported, { at .. "chords.KeyB", at .. "chords.ctrl_KeyB", at .. "colour", at .. "keys.Tab",
				at .. "keys.caps_lock", at .. "name", "keyboards.desk" })
		end)
	end)
end

return M
