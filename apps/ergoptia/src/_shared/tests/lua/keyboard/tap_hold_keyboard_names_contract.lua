--- _shared/tests/lua/keyboard/tap_hold_keyboard_names_contract.lua

--- ==============================================================================
--- MODULE: Keyboards Set Apart, Edges and Reasons
--- DESCRIPTION:
--- What tap_hold.engine.keyboards answers at the edges of its names, and the
--- reason it gives for each entry it leaves out.
--- ==============================================================================

local Keyboards = require("tap_hold.engine.keyboards")

local M = {}

local function is_table(value)
	if type(value) ~= "table" then return false end
	for key in pairs(value) do if type(key) ~= "string" then return false end end
	return true
end

--- @return table|nil keyboards, table reports "path | detail", sorted
local function read(document)
	local reported = {}
	local keyboards = Keyboards.read(document, is_table, function(path, detail)
		reported[#reported + 1] = table.concat(path, ".") .. " | " .. tostring(detail)
	end)
	table.sort(reported)
	return keyboards, reported
end

local function name_cases(helpers)
	helpers.it("names a model that has only one of its two numbers", function()
		helpers.assert_eq(Keyboards.model_id(0, 5), "0000_0005")
		helpers.assert_eq(Keyboards.model_id(5, 0), "0005_0000")
		helpers.assert_eq(Keyboards.model_id(1, "2"), nil)
	end)

	helpers.it("reads a chord of every modifier", function()
		helpers.assert_eq(Keyboards.parse_chord("alt_KeyA"), { mods = { alt = true }, code = "KeyA" })
		helpers.assert_eq(Keyboards.parse_chord("super_KeyA"), { mods = { super = true }, code = "KeyA" })
		helpers.assert_eq(Keyboards.parse_chord("ctrl_alt_shift_super_F1"),
			{ mods = { ctrl = true, alt = true, shift = true, super = true }, code = "F1" })
		helpers.assert_eq(Keyboards.parse_chord(3), nil)
		helpers.assert_eq(Keyboards.is_key(3), false)
	end)

	helpers.it("reads the HID usage of a key with no code", function()
		helpers.assert_eq({ Keyboards.parse_usage("usage_000c_0192") }, { 12, 402 })
		helpers.assert_eq({ Keyboards.parse_usage("usage_0100_0100") }, { 256, 256 })
		for _, other in ipairs({ "KeyA", "usage_000C_0192", 3 }) do
			helpers.assert_eq(select("#", Keyboards.parse_usage(other)), 2)
			helpers.assert_eq({ Keyboards.parse_usage(other) }, {}, tostring(other))
		end
	end)

	helpers.it("answers two nothings for a binding of no key set apart", function()
		for _, other in ipairs({ 3, "tap_hold__caps_lock", "other__built_in__KeyA", "tap_hold__desk__KeyA" }) do
			helpers.assert_eq(select("#", Keyboards.parse_binding(other)), 2, tostring(other))
			helpers.assert_eq({ Keyboards.parse_binding(other) }, {}, tostring(other))
		end
	end)
end

local CHORD_RULE = "a chord is modifiers in the order ctrl, alt, shift, super, then a key (ctrl_shift_KeyA)"

local function reason_cases(helpers)
	helpers.it("gives the reason of each entry it leaves out", function()
		local keyboards, reported = read({ keyboards = {
			desk = {}, built_in = 3,
			["046d_c31c"] = { name = 3, colour = "red", keys = { caps_lock = {}, Tab = "copy" },
				chords = { KeyB = "cut", ctrl_KeyB = "" } },
			["046d_c31d"] = { keys = 3, chords = { ctrl_KeyA = 4 } },
		} })
		helpers.assert_eq(reported, {
			"keyboards.046d_c31c.chords.KeyB | " .. CHORD_RULE,
			"keyboards.046d_c31c.chords.ctrl_KeyB | it must name an action",
			"keyboards.046d_c31c.colour | no keyboard has this field",
			"keyboards.046d_c31c.keys.Tab | it must be a table",
			"keyboards.046d_c31c.keys.caps_lock | a key is named by its physical code (KeyA, CapsLock)",
			"keyboards.046d_c31c.name | it must be a string",
			"keyboards.046d_c31d.chords.ctrl_KeyA | it must name an action",
			"keyboards.046d_c31d.keys | it must be a table",
			"keyboards.built_in | it must be a table",
			"keyboards.desk | a keyboard is named by its model (046d_c31c) or built_in",
		})
		helpers.assert_eq(keyboards, { ["046d_c31c"] = { keys = {}, chords = {} }, ["046d_c31d"] = { keys = {}, chords = {} } })
	end)

	helpers.it("reads a keyboard that sets no key or chord without a word", function()
		local keyboards, reported = read({ keyboards = { built_in = { name = "Mine" } } })
		helpers.assert_eq({ keyboards, reported }, { { built_in = { name = "Mine", keys = {}, chords = {} } }, {} })
	end)

	helpers.it("reports a section that is no table of keyboards", function()
		for _, section in ipairs({ 3, "x", { "a" } }) do
			local keyboards, reported = read({ keyboards = section })
			helpers.assert_eq(keyboards, nil)
			helpers.assert_eq(reported, { "keyboards | it must be a table of keyboards" })
		end
		helpers.assert_eq(Keyboards.read(nil, is_table, error), nil)
	end)
end

--- @param helpers table The driver's test helpers.
--- @param driver string "linux" or "macos".
function M.register(helpers, driver)
	helpers.describe("keyboards set apart: edges (" .. driver .. ") (keyboards-edges)", function()
		name_cases(helpers)
		reason_cases(helpers)
	end)
end

return M
