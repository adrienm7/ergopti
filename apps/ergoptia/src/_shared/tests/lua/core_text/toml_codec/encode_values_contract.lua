--- _shared/tests/lua/core_text/toml_codec/encode_values_contract.lua

--- ==============================================================================
--- MODULE: TOML Codec Encoder Contract
--- DESCRIPTION:
--- The exact bytes the shared codec writes for each kind of value and for a
--- whole document.
---
--- FEATURES & RATIONALE:
--- 1. Whole outputs: a save is diffed by the user, so spacing and order count.
--- 2. The two runtimes differ on one point only, the float subtype of Lua 5.4;
---    each such expectation names its runtime.
--- ==============================================================================

local M = {}

local Codec = require("core.text.engine.toml_codec.codec")
local Support = require("tests.lua.core_text.toml_codec.support")

-- LuaJIT has no integer subtype, so it cannot tell 0 from 0.0 by itself.
local HAS_FLOAT_SUBTYPE = math.type ~= nil
local NAN = 0 / 0
local NEGATIVE_ZERO = -1 / math.huge

--- Registers the literal of each value and key.
--- @param helpers table The driver's test helpers.
local function register_values(helpers)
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
end

--- Registers the layout of whole documents.
--- @param helpers table The driver's test helpers.
local function register_documents(helpers)
	helpers.describe("TOML codec: encoded documents", function()
		helpers.it("(toml-codec-encode) writes the preamble alone for an empty root, nothing for a non-table", function()
			helpers.assert_eq(Codec.encode({}), Support.PREAMBLE)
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
				Support.PREAMBLE, "list = [1]", "records = [{ x = 1 }]", "zeta = 1",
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
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	register_values(helpers)
	register_documents(helpers)
end

return M
