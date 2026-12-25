--- _shared/tests/lua/core_text/toml_codec/decode_receipts_contract.lua

--- ==============================================================================
--- MODULE: TOML Codec Decode Receipt Contract
--- DESCRIPTION:
--- What the optional receipt of a decode records about arrays and bare tokens,
--- and what decoding a long or a repeated text costs.
---
--- FEATURES & RATIONALE:
--- 1. Instructions, not a clock: the same figure on a busy host.
--- ==============================================================================

local M = {}

local Codec = require("core.text.engine.toml_codec.codec")
local Instructions = require("tests.lua.core.instruction_count")

-- The memo keeps four texts; a copy costs far less than an eighth of a decode.
local MEMO_TEXTS = 4
local REPEAT_SHARE_MAX = 1 / 8
local FILLER_LINES = 300

-- One long run of characters inside each kind of array element.
local LONG_RUN = 5000
local LONG_ELEMENTS = { { "", "" }, { '"', '"' }, { "'", "'" } }

--- Registers the cost of a long value.
--- @param helpers table The driver's test helpers.
local function register_costs(helpers)
	helpers.describe("TOML codec: cost of a long value", function()
		helpers.it("(toml-codec-decode) copies a run of plain characters at once", function()
			local run = ("x"):rep(LONG_RUN)
			for _, quotes in ipairs(LONG_ELEMENTS) do
				local element = quotes[1] .. run .. quotes[2]
				local stripped
				local strip_cost = Instructions.of(function() stripped = Codec.strip_inline_comment(element .. "# c") end)
				helpers.assert_eq(stripped, element)
				helpers.assert_true(strip_cost < LONG_RUN, "stripping costs less than one instruction a character: " .. strip_cost)
				local decoded
				local decode_cost = Instructions.of(function() decoded = Codec.decode("value = [" .. element .. ", 1]") end)
				helpers.assert_eq(decoded, { value = { run, 1 } })
				helpers.assert_true(decode_cost < LONG_RUN, "decoding costs less than one instruction a character: " .. decode_cost)
			end
		end)

		helpers.it("(toml-codec-decode) returns a line without a hash as it is", function()
			local line = ("'x' "):rep(LONG_RUN)
			local stripped
			local cost = Instructions.of(function() stripped = Codec.strip_inline_comment(line) end)
			helpers.assert_eq(stripped, line)
			helpers.assert_true(cost < LONG_RUN, "no quote is even looked at: " .. cost)
		end)
	end)
end

--- Registers what a receipt records.
--- @param helpers table The driver's test helpers.
local function register_receipts(helpers)
	helpers.describe("TOML codec: decode receipts", function()
		helpers.it("(toml-codec-decode) records every array, number and bare token under its own table", function()
			local document, shapes = Codec.decode_with_shapes(table.concat({
				"n = 1_0 # c", "day = 2026-10-05", 'text = "x"', "flag = true", "map = {}", "none = []",
				"list = [0x1F, [1.0], 07:32:00, { hex = 0xA, at = 08:00:00 }]",
				"in.dotted = 3", "long = [", "1e2,", "2", "]", "[[rows]]", "k = +5", "[[rows]]", "k = 6",
			}, "\n"))
			helpers.assert_true(shapes.document == document, "the receipt names its document")
			local list = document.list
			local arrays = {}
			for array, marked in pairs(shapes.arrays) do
				helpers.assert_eq(marked, true)
				arrays[#arrays + 1] = array
			end
			helpers.assert_eq(#arrays, 5)
			for _, array in ipairs({ document.none, list, list[2], document.long, document.rows }) do
				helpers.assert_eq(shapes.arrays[array], true)
			end
			helpers.assert_eq(shapes.numbers, {
				[document] = { n = { value = 10, token = "1_0" } },
				[list] = { { value = 31, token = "0x1F" } },
				[list[2]] = { { value = 1, token = "1.0" } },
				[list[4]] = { hex = { value = 10, token = "0xA" } },
				[document["in"]] = { dotted = { value = 3, token = "3" } },
				[document.long] = { { value = 100, token = "1e2" }, { value = 2, token = "2" } },
				[document.rows[1]] = { k = { value = 5, token = "+5" } },
				[document.rows[2]] = { k = { value = 6, token = "6" } },
			})
			helpers.assert_eq(shapes.strings, {
				[document] = { day = { value = "2026-10-05", token = "2026-10-05" } },
				[list] = { [3] = { value = "07:32:00", token = "07:32:00" } },
				[list[4]] = { at = { value = "08:00:00", token = "08:00:00" } },
			})
		end)

		helpers.it("(toml-codec-decode) keeps two tokens of one table in one receipt", function()
			local document, shapes = Codec.decode_with_shapes("a = 1\nb = 2\nc = x\nd = y")
			helpers.assert_eq(shapes.numbers[document], { a = { value = 1, token = "1" }, b = { value = 2, token = "2" } })
			helpers.assert_eq(shapes.strings[document], { c = { value = "x", token = "x" }, d = { value = "y", token = "y" } })
		end)

		helpers.it("(toml-codec-decode) gives an empty receipt for no source, and a private one each time", function()
			for _, source in ipairs({ "", false }) do
				local document, shapes = Codec.decode_with_shapes(source)
				helpers.assert_eq(document, {})
				helpers.assert_eq(shapes, { arrays = {}, numbers = {}, strings = {}, document = {} })
				helpers.assert_true(shapes.document == document)
			end
			local first, first_shapes = Codec.decode_with_shapes("list = [1]")
			first.list[1] = "changed"
			first_shapes.arrays[first.list] = nil
			local second, second_shapes = Codec.decode_with_shapes("list = [1]")
			helpers.assert_eq(second, { list = { 1 } })
			helpers.assert_eq(second_shapes.arrays[second.list], true)
		end)
	end)
end

--- Registers the bound of both decode memos.
--- @param helpers table The driver's test helpers.
local function register_memos(helpers)
	helpers.describe("TOML codec: bounded decode memos", function()
		for _, name in ipairs({ "decode", "decode_with_shapes" }) do
			helpers.it("(toml-codec-decode) " .. name .. " keeps the four newest texts", function()
				local texts = {}
				for index = 1, MEMO_TEXTS + 1 do
					texts[index] = ("# " .. name .. index .. "\n"):rep(FILLER_LINES) .. "a = " .. index
				end
				local function cost(index)
					return Instructions.of(function() Codec[name](texts[index]) end)
				end
				local full = cost(1)
				helpers.assert_true(full > 0, "the counter must count")
				for index = 2, MEMO_TEXTS do cost(index) end
				-- Something that is not text takes no place in the memo.
				Codec[name](nil)
				helpers.assert_true(cost(1) < full * REPEAT_SHARE_MAX, "the oldest of four texts is still a copy")
				cost(MEMO_TEXTS + 1)
				helpers.assert_true(cost(2) > full * REPEAT_SHARE_MAX, "a fifth text drops the oldest one")
				helpers.assert_eq((Codec[name](texts[2])), { a = 2 })
			end)
		end
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	register_costs(helpers)
	register_receipts(helpers)
	register_memos(helpers)
end

return M
