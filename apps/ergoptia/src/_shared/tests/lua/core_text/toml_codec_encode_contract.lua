--- _shared/tests/lua/core_text/toml_codec_encode_contract.lua

--- ==============================================================================
--- MODULE: TOML Codec Encoder Contract
--- DESCRIPTION:
--- The exact bytes the shared codec writes for each kind of value and for a
--- whole document, and which source tokens a decode receipt lets it keep.
---
--- FEATURES & RATIONALE:
--- 1. Whole outputs: a save is diffed by the user, so spacing and order count.
--- 2. The two runtimes differ on one point only, the float subtype of Lua 5.4;
---    each such expectation names its runtime.
--- ==============================================================================

local M = {}

local PREAMBLE = "# Hammerspoon configuration — auto-generated. Hand-edits are\n"
	.. "# preserved across saves provided the file remains valid TOML.\n"
-- LuaJIT has no integer subtype, so it cannot tell 0 from 0.0 by itself.
local HAS_FLOAT_SUBTYPE = math.type ~= nil
local NAN = 0 / 0
local NEGATIVE_ZERO = -1 / math.huge

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local Codec = require("core.text.engine.toml_codec.codec")

	-- What a refused call raises, without the source position a runner's own
	-- assert may add in front of it.
	local function refusal(call, ...)
		local ok, failure = pcall(call, ...)
		helpers.assert_eq(ok, false, "the call is refused")
		return (failure:gsub("^.-:%d+: ", ""))
	end

	-- The first field of a one-field document, encoded again after a change.
	local function reencoded(source, change)
		local document, shapes = Codec.decode_with_shapes(source)
		return Codec.encode_value_with_shapes(change, shapes, document, "value")
	end

	helpers.describe("TOML codec: encoded values", function()
		helpers.it("(toml-codec-encode) writes each kind of value as its exact literal", function()
			local cases = {
				{ "plain", '"plain"' }, { 'a"b\\c\n', '"a\\"b\\\\c\\n"' }, { "", '""' },
				{ true, "true" }, { false, "false" },
				{ 0, "0" }, { -7, "-7" }, { 1.0, "1" }, { 0.35, "0.35" }, { -2.5, "-2.5" },
				{ math.huge, "+inf" }, { -math.huge, "-inf" }, { NAN, "nan" },
				{ NEGATIVE_ZERO, "0" },
				-- Whole numbers keep their digits below 1e15; a float from there on
				-- takes the shortest spelling.
				{ 999999999999999.0, "999999999999999" }, { -999999999999999.0, "-999999999999999" },
				{ 1e15, "1e+15" }, { -1e15, "-1e+15" }, { 1e15 + 1.0, "1000000000000001" },
				{ { 1, "a", false, { 2 } }, '[1, "a", false, [2]]' },
				{ {}, "{  }" }, { { {} }, "[{  }]" },
				{ { 1, nil, 3 }, "{ 1 = 1, 3 = 3 }" },
				{ { [0] = 1 }, "{ 0 = 1 }" }, { { [2] = 1 }, "{ 2 = 1 }" },
				{ { 1, name = 2 }, "{ 1 = 1, name = 2 }" },
				{ { b = { d = 1, c = { true } }, a = "x" }, '{ a = "x", b = { c = [true], d = 1 } }' },
			}
			for _, case in ipairs(cases) do
				helpers.assert_eq(Codec.encode_value(case[1]), case[2], "literal " .. case[2])
			end
			helpers.assert_eq(Codec.encode_value(print), '""', "a value TOML cannot hold is an empty string")
		end)

		helpers.it("(toml-codec-encode) keeps every digit of an integer past the float range", function()
			-- Lua 5.4 holds these as integers; LuaJIT only has the double.
			helpers.assert_eq(Codec.encode_value(1000000000000000),
				HAS_FLOAT_SUBTYPE and "1000000000000000" or "1e+15")
			helpers.assert_eq(Codec.encode_value(9007199254740993),
				HAS_FLOAT_SUBTYPE and "9007199254740993" or "9007199254740992")
		end)

		helpers.it("(toml-codec-encode) quotes every key that is not bare", function()
			local cases = {
				{ "aZ09_-", "aZ09_-" }, { "a b", '"a b"' }, { "a.b", '"a.b"' }, { "", '""' },
				{ "é", '"é"' }, { 'q"', '"q\\""' }, { "a:", '"a:"' }, { ":a", '":a"' }, { 12, "12" },
				{ 1.5, '"1.5"' },
			}
			for _, case in ipairs(cases) do
				helpers.assert_eq(Codec.encode_value({ [case[1]] = true }), "{ " .. case[2] .. " = true }",
					"key " .. case[2])
			end
		end)
	end)

	helpers.describe("TOML codec: encoded documents", function()
		helpers.it("(toml-codec-encode) writes the preamble alone for an empty root, nothing for a non-table", function()
			helpers.assert_eq(Codec.encode({}), PREAMBLE)
			for _, value in ipairs({ "text", 3, true }) do helpers.assert_eq(Codec.encode(value), "") end
			helpers.assert_eq(Codec.encode(nil), "")
		end)

		helpers.it("(toml-codec-encode) puts values before sections, with fixed spacing", function()
			local document = {
				zeta = 1, list = { 1 }, records = { { x = 1 } },
				alpha = { value = 1, inner = { deep = 2 }, void = {} },
				["only maps"] = { ["the child"] = { x = 1 } },
				empty = {},
			}
			helpers.assert_eq(Codec.encode(document), table.concat({
				PREAMBLE, "list = [1]", "records = [{ x = 1 }]", "zeta = 1",
				"", "", "", "", "", "[alpha]", "value = 1",
				"", "", "", "[alpha.inner]", "deep = 2",
				"", "", "", "[alpha.void]",
				"", "", "", "", "", "[empty]",
				-- A section that only holds sections needs no header of its own.
				"", "", "", '["only maps"."the child"]', "x = 1", "",
			}, "\n"))
		end)

		helpers.it("(toml-codec-encode) sorts values and sections by their text", function()
			local values, sections = {}, {}
			for number = 1, 12 do values[number * 2] = number; sections["s" .. number] = { v = number } end
			local lines, headers = {}, {}
			for key in Codec.encode({ m = values }):gmatch("\n(%d+) = ") do lines[#lines + 1] = key end
			for header in Codec.encode(sections):gmatch("%[(s%d+)%]") do headers[#headers + 1] = header end
			helpers.assert_eq(table.concat(lines, " "), "10 12 14 16 18 2 20 22 24 4 6 8")
			helpers.assert_eq(table.concat(headers, " "), "s1 s10 s11 s12 s2 s3 s4 s5 s6 s7 s8 s9")
		end)
	end)

	helpers.describe("TOML codec: encoding with a source receipt", function()
		helpers.it("(toml-codec-encode) keeps the token of an unchanged number, and only then", function()
			local cases = {
				{ "1e2", 100.0, "1e2" }, { "1e2", 101, "101" }, { "0x10", 16, "0x10" }, { "+5", 5, "+5" },
				{ "-nan", NAN, "-nan" }, { "nan", 5, "5" }, { "5", NAN, "nan" }, { "+inf", math.huge, "+inf" },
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
				PREAMBLE, "date = 2026-10-05", "empty = []",
				"", "", "", "", "", "[section]", "none = []",
				"rows = [1e2, 07:32:00, { hex = 0x1F, none = [] }]", "",
			}, "\n"))
			helpers.assert_eq(Codec.encode(document), table.concat({
				PREAMBLE, 'date = "2026-10-05"',
				"", "", "", "", "", "[empty]",
				"", "", "", "", "", "[section]", 'rows = [100, "07:32:00", { hex = 31, none = {  } }]',
				"", "", "", "[section.none]",
			}, "\n"), "the default encoder ignores where a value came from")
		end)

		helpers.it("(toml-codec-encode) refuses an array receipt whose table is no longer an array", function()
			local named = "TOML array receipt cannot discard named or invalid slots"
			for _, slot in ipairs({ "name", 0, -1, 1.5 }) do
				local document, shapes = Codec.decode_with_shapes("value = [1, 2]")
				document.value[slot] = 3
				helpers.assert_eq(refusal(Codec.encode_with_shapes, document, shapes), named, "slot " .. tostring(slot))
			end
			for _, hole in ipairs({ 1, 2 }) do
				local document, shapes = Codec.decode_with_shapes("value = [1, 2, 3]")
				document.value[hole] = nil
				helpers.assert_eq(refusal(Codec.encode_with_shapes, document, shapes), "TOML array receipt requires dense slots", "hole " .. hole)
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
					helpers.assert_eq(refusal(Codec[name], {}, receipt), missing, name)
				end
			end
			local document, shapes = Codec.decode_with_shapes("value = 1")
			local twin = Codec.decode_with_shapes("value = 1")
			helpers.assert_eq(refusal(Codec.encode_with_shapes, twin, shapes), "TOML shape receipt belongs to another document")
			helpers.assert_eq(Codec.encode_with_shapes(document, shapes), PREAMBLE .. "\nvalue = 1\n")
		end)
	end)
end

return M
