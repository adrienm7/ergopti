--- _shared/tests/lua/core_text/toml_batch/candidates_contract.lua

--- ==============================================================================
--- MODULE: TOML Batch Candidates Contract
--- DESCRIPTION:
--- The proof a batch gives of its own result: a value the encoder got wrong, a
--- decoder without its evidence or a failing collaborator is a refusal with a
--- reason, never an acknowledged save.
--- ==============================================================================

local M = {}

local WRITER = "core.text.engine.toml_codec.writer"
local LEAF_ROWS = "core.text.engine.toml_codec.leaf_rows"
local CODEC = "core.text.engine.toml_codec.codec"
local Rows = require("tests.lua.core_text.toml_batch.rows")
local set, del, literal, prepare, refused, with_function = Rows.set, Rows.del, Rows.literal, Rows.prepare, Rows.refused, Rows.with_function
local AMBIGUOUS_DOCUMENT = "the batch cannot address the destination without ambiguous TOML keys"
local INVALID_SOURCE = "the existing destination is not valid TOML"

local function register_wrong_values(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)
	local LeafRows = require(LEAF_ROWS)

	it("batch refusals never acknowledge a value the encoder got wrong", function()
		local SCALAR = "the root scalar candidate differs from the requested value"
		local NUMBER = "the numeric scalar candidate differs from the requested value"
		local negative_zero = tonumber("-0.0")
		local function wrong(text) return function() return function() return text end end end
		for _, case in ipairs({
			{ "another number", "a.x=1\n", 2, "3", SCALAR }, { "text for a number", "a.x=1\n", 2, '"2"', SCALAR },
			{ "a lost sign", "a.x=1\n", negative_zero, "0", SCALAR }, { "an invented sign", "a.x=1\n", 0, "-0.0", SCALAR },
			{ "another text", 'a.x="r"\n', "s", '"t"', SCALAR }, { "inline", "a={x=1}\n", 2, "3", SCALAR },
			{ "under a header", "[a]\nx=1\n", 2, "3", NUMBER }, { "under a header, text", "[a]\nx=1\n", 2, '"2"', NUMBER },
			{ "under a header of another case", "[A]\nx=1\n", 2, "3", NUMBER }, { "a new key there", "[A]\n", 2, "3", NUMBER },
			{ "under a header, a lost sign", "[a]\nx=1\n", negative_zero, "0", NUMBER }, { "a new table", "", 2, "3", NUMBER },
			{ "digits a double cannot tell apart", "[a]\nx=1\n", -9223372036854775808, "-9223372036854775807", NUMBER },
		}) do
			with_function(LeafRows, "value_literal", wrong(case[4]), function()
				eq(prepare(Writer, case[2], { set("a", "x", case[3]) }), refused(case[5]), case[1])
			end)
			eq(prepare(Writer, case[2], { set("a", "x", case[3]) })[1], true, "the honest encoder is accepted")
		end
	end)
end

local function register_encoder_failures(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)
	local LeafRows = require(LEAF_ROWS)
	local Codec = require(CODEC)

	it("batch refusals turn an encoder failure into a reason", function()
		local NUMBER = "the numeric scalar cannot be encoded exactly"
		local function failing() return function() error("controlled encoder failure") end end
		with_function(LeafRows, "value_literal", failing, function()
			eq(prepare(Writer, "[a]\nx=1\n", { set("a", "x", 2) }), refused(NUMBER))
			eq(prepare(Writer, 'a.x="r"\n', { set("a", "x", "s") }), refused("the root scalar cannot be encoded exactly"))
			eq(prepare(Writer, "a.x=1\n", { del("a", "x") })[3], "", "a removal encodes nothing")
		end)
		with_function(LeafRows, "value_literal", function() return function() return 2 end end, function()
			eq(prepare(Writer, "[a]\nx=1\n", { set("a", "x", 2) }), refused(NUMBER), "a literal is text")
		end)
		with_function(Codec, "encode_value", failing, function()
			eq(prepare(Writer, 'a={x="r"}\n', { set("a", "x", "s") }), refused("the inline scalar cannot be encoded exactly"))
		end)
	end)
end

local function register_lost_values(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)
	local LeafRows = require(LEAF_ROWS)

	it("batch refusals look for the requested value in the candidate itself", function()
		local SCALAR = "the root scalar candidate differs from the requested value"
		local NUMBER = "the numeric scalar candidate differs from the requested value"
		local dotted, header = 'a.x = "r"\n', "[a]\nx = 1\n"
		for _, case in ipairs({
			{ "a value that is gone", dotted, set("a", "x", "s"), { a = {} }, SCALAR }, { "a table that is gone", dotted, set("a", "x", "s"), {}, SCALAR },
			{ "a value that is still there", dotted, del("a", "x"), { a = { x = "r" } }, SCALAR },
			{ "a number that is gone", header, set("a", "x", 2), { a = {} }, NUMBER }, { "a number whose table is gone", header, set("a", "x", 2), {}, NUMBER },
			{ "a number without its digits", header, set("a", "x", 2), { a = { x = 2 } }, NUMBER },
		}) do
			with_function(LeafRows, "decode_source", function(original)
				return function(content)
					if content == case[2] then return original(content) end
					return case[4], { arrays = {}, numbers = {}, strings = {} }
				end
			end, function() eq(prepare(Writer, case[2], { case[3] }), refused(case[5]), case[1]) end)
		end
	end)
end

local function register_evidence(helpers)
	local it, eq, Writer = helpers.it, helpers.assert_eq, require(WRITER)
	local LeafRows = require(LEAF_ROWS)

	it("batch refusals need the decoder's evidence of the source and of the candidate", function()
		local source, rows = "[a]\nx=1\n", { set("a", "x", 2) }
		for _, broken in ipairs({
			function() error("controlled decoder failure") end, function() return nil end, function() return {} end, function() return {}, {} end,
			function() return "document", { numbers = {}, arrays = {} } end,
		}) do
			with_function(LeafRows, "decode_source", function() return broken end, function()
				eq(prepare(Writer, source, rows), refused(INVALID_SOURCE))
			end)
			with_function(LeafRows, "decode_source", function(original)
				return function(content) return (content == source and original or broken)(content) end
			end, function() eq(prepare(Writer, source, rows), refused(AMBIGUOUS_DOCUMENT)) end)
		end
		with_function(require("core.text.engine.toml_codec.record_scanner"), "scan_records", function()
			return function() return nil, "controlled scanner refusal" end
		end, function() eq(prepare(Writer, source, rows), refused("controlled scanner refusal")) end)
	end)
end

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("toml batch candidates: the result is checked before it is offered", function()
		register_wrong_values(helpers)
		register_encoder_failures(helpers)
		register_lost_values(helpers)
		register_evidence(helpers)
	end)
end

return M
