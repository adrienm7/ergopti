--- _shared/tests/lua/core_text/toml_codec/encode_receipts_contract.lua

--- ==============================================================================
--- MODULE: TOML Codec Receipt Encoding Contract
--- DESCRIPTION:
--- Which source tokens and empty arrays a decode receipt lets the encoder keep,
--- and which receipts it refuses.
---
--- FEATURES & RATIONALE:
--- 1. The two runtimes differ on one point only, the float subtype of Lua 5.4;
---    each such expectation names its runtime.
--- ==============================================================================

local M = {}

local Codec = require("core.text.engine.toml_codec.codec")
local Support = require("tests.lua.core_text.toml_codec.support")

-- LuaJIT has no integer subtype, so it cannot tell 0 from 0.0 by itself.
local HAS_FLOAT_SUBTYPE = math.type ~= nil
local NAN = 0 / 0
local NEGATIVE_ZERO = -1 / math.huge

-- The first field of a one-field document, encoded again after a change.
-- The first field of a one-field document, encoded again after a change.
local function reencoded(source, change)
	local document, shapes = Codec.decode_with_shapes(source)
	return Codec.encode_value_with_shapes(change, shapes, document, "value")
end

--- Registers the tokens a receipt keeps.
--- @param helpers table The driver's test helpers.
local function register_tokens(helpers)
	helpers.describe("TOML codec: encoding with a source receipt", function()
		helpers.it("(toml-codec-encode) keeps the token of an unchanged number, and only then", function()
			local cases = {
				{ "1e2", 100.0, "1e2" }, { "1e2", 101, "101" }, { "0x10", 16, "0x10" }, { "+5", 5, "+5" },
				{ "-nan", NAN, "-nan" }, { "nan", 5, "5" }, { "nan", 1.5, "1.5" }, { "5", NAN, "nan" }, { "1.5", NAN, "nan" }, { "+inf", math.huge, "+inf" },
				{ "inf", math.huge, "inf" }, { "inf", -math.huge, "-inf" },
				{ "0.0", 0.0, "0.0" }, { "0", 0, "0" }, { "0e0", 0.0, "0e0" }, { "-0.0", NEGATIVE_ZERO, "-0.0" },
				{ "0.0", NEGATIVE_ZERO, "-0.0" }, { "0", NEGATIVE_ZERO, "-0.0" }, { "-0.0", 0.0, "0.0" },
				{ "-0e0", 0.0, "0.0" }, { "-0E0", 0.0, "0.0" }, { "7", NEGATIVE_ZERO, "-0.0" },
				-- Another number's spelling says nothing about a new zero.
				{ "1.5", 0, "0" }, { "true", 0, "0" },
			}
			for _, case in ipairs(cases) do
				helpers.assert_eq(reencoded("value = " .. case[1], case[2]), case[3],
					"source " .. case[1] .. " now " .. tostring(case[2]))
			end
			-- Lua 5.4 sees that 1.0 became the integer 1; LuaJIT sees one number.
			helpers.assert_eq(reencoded("value = 1.0", 1), HAS_FLOAT_SUBTYPE and "1" or "1.0")
			helpers.assert_eq(reencoded("value = 1", 1.0), "1")
			helpers.assert_eq(reencoded("value = 7", 0.0), HAS_FLOAT_SUBTYPE and "0.0" or "0")
			-- Lua 5.4 reads -0 as the integer 0; LuaJIT keeps its sign, so a plain
			-- zero is another value there, and the token shows no float.
			helpers.assert_eq(reencoded("value = -0", 0), HAS_FLOAT_SUBTYPE and "-0" or "0")
			helpers.assert_eq(reencoded("value = 0.0", 0), HAS_FLOAT_SUBTYPE and "0" or "0.0")
		end)

		helpers.it("(toml-codec-encode) keeps a bare date, but quotes a changed or a plain string", function()
			helpers.assert_eq(reencoded("value = 2026-10-05", "2026-10-05"), "2026-10-05")
			helpers.assert_eq(reencoded("value = 2026-10-05", "2026-10-06"), '"2026-10-06"')
			helpers.assert_eq(reencoded('value = "2026-10-05"', "2026-10-05"), '"2026-10-05"')
			local document, shapes = Codec.decode_with_shapes("value = 2026-10-05\nother = 1")
			helpers.assert_eq(Codec.encode_value_with_shapes("2026-10-05", shapes, document, "other"), '"2026-10-05"',
				"a token belongs to its own field")
			helpers.assert_eq(Codec.encode_value_with_shapes("2026-10-05", shapes), '"2026-10-05"',
				"a value without an owner has no token")
			helpers.assert_eq(Codec.encode_value_with_shapes(100, shapes), "100")
		end)

		helpers.it("(toml-codec-encode) needs only the array identities of a receipt", function()
			local list = {}
			local shapes = { arrays = { [list] = true } }
			helpers.assert_eq(Codec.encode_value_with_shapes(list, shapes), "[]")
			helpers.assert_eq(Codec.encode_value_with_shapes({ "a", 2, {} }, shapes, {}, "k"), '["a", 2, {  }]')
		end)

		helpers.it("(toml-codec-encode) keeps tokens and empty arrays at every depth of a document", function()
			local source = 'date = 2026-10-05\nempty = []\n[section]\nrows = [1e2, 07:32:00, { hex = 0x1F, none = [] }]\nnone = []\n'
			local document, shapes = Codec.decode_with_shapes(source)
			helpers.assert_eq(Codec.encode_with_shapes(document, shapes), table.concat({
				Support.PREAMBLE, "date = 2026-10-05", "empty = []",
				"", "", "", "", "", "[section]", "none = []",
				"rows = [1e2, 07:32:00, { hex = 0x1F, none = [] }]", "",
			}, "\n"))
			helpers.assert_eq(Codec.encode(document), table.concat({
				Support.PREAMBLE, 'date = "2026-10-05"',
				"", "", "", "", "", "[empty]",
				"", "", "", "", "", "[section]", 'rows = [100, "07:32:00", { hex = 31, none = {  } }]',
				"", "", "", "[section.none]",
			}, "\n"), "the default encoder ignores where a value came from")
		end)
	end)
end

--- Registers the receipts the encoder refuses.
--- @param helpers table The driver's test helpers.
local function register_refusals(helpers)
	helpers.describe("TOML codec: refused source receipts", function()
		helpers.it("(toml-codec-encode) refuses an array receipt whose table is no longer an array", function()
			local named = "TOML array receipt cannot discard named or invalid slots"
			for _, slot in ipairs({ "name", 0, -1, 1.5 }) do
				local document, shapes = Codec.decode_with_shapes("value = [1, 2]")
				document.value[slot] = 3
				helpers.assert_eq(Support.refusal(helpers, Codec.encode_with_shapes, document, shapes),
					named, "slot " .. tostring(slot))
			end
			for _, hole in ipairs({ 1, 2 }) do
				local document, shapes = Codec.decode_with_shapes("value = [1, 2, 3]")
				document.value[hole] = nil
				helpers.assert_eq(Support.refusal(helpers, Codec.encode_with_shapes, document, shapes),
					"TOML array receipt requires dense slots", "hole " .. hole)
			end
			local document, shapes = Codec.decode_with_shapes("value = [1, 2]")
			document.value[3] = 3
			helpers.assert_eq(Codec.encode_value_with_shapes(document.value, shapes), "[1, 2, 3]", "it may still grow")
		end)

		helpers.it("(toml-codec-encode) refuses a missing receipt and one of another document", function()
			local missing = "TOML encoding needs its shape receipt"
			local receipts = { false, "arrays", {}, { arrays = true } }
			for _, receipt in ipairs(receipts) do
				for _, name in ipairs({ "encode_with_shapes", "encode_value_with_shapes" }) do
					helpers.assert_eq(Support.refusal(helpers, Codec[name], {}, receipt), missing, name)
				end
			end
			local document, shapes = Codec.decode_with_shapes("value = 1")
			local twin = Codec.decode_with_shapes("value = 1")
			helpers.assert_eq(Support.refusal(helpers, Codec.encode_with_shapes, twin, shapes),
				"TOML shape receipt belongs to another document")
			helpers.assert_eq(Codec.encode_with_shapes(document, shapes), Support.PREAMBLE .. "\nvalue = 1\n")
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	register_tokens(helpers)
	register_refusals(helpers)
end

return M
