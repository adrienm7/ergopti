--- _shared/tests/lua/core_text/text_utils/slices_contract.lua

--- ==============================================================================
--- MODULE: Text Utilities Slices Contract
--- DESCRIPTION:
--- Pins the character and byte ranges utils_core.lua cuts and splices, with the
--- exact refusals, on both utf8 libraries whatever the interpreter.
--- ==============================================================================

local M = {}

local Copies = require("tests.lua.core_text.text_utils.module_copies")
local load_under, host_library, on_both = Copies.load_under, Copies.host_library, Copies.on_both
local raises = Copies.raises
local finds_nothing = Copies.finds_nothing
local Instructions = require("tests.lua.core.instruction_count")

-- Characters of a text whose bounded prefix must not read them all.
local LONG_RUN = 3000

--- Character slices.
--- @param helpers table Driver test API.
local function register_slices(helpers)
	helpers.describe("text_utils: character slices", function()
		helpers.it("utf8_sub follows inclusive, negative and out-of-range indices", function()
			on_both(function(text, name)
				for _, row in ipairs({
					{ 1, 1, "é" }, { 2, 3, "a漢" }, { 2, 2, "a" }, { 4, 4, "z" }, { 3, 4, "漢z" },
					{ 2, nil, "a漢z" }, { nil, 2, "éa" }, { nil, nil, "éa漢z" }, { "2", "3", "a漢" },
					{ -1, nil, "z" }, { -2, -1, "漢z" }, { -4, 1, "é" }, { 1, -3, "éa" }, { 1, -4, "é" },
					-- Zero is before the first character: an open start, an empty end.
					{ 0, 2, "éa" }, { 1, 0, "" }, { 0, 0, "" },
					{ -9, 2, "éa" }, { 3, 9, "漢z" }, { 1, -9, "" },
					-- Past the last character there is nothing left to return.
					{ 5, nil, "" }, { 5, 5, "" }, { 9, 9, "" }, { 5, -1, "" }, { 3, 2, "" }, { 4, 1, "" },
				}) do
					helpers.assert_eq(text.utf8_sub("éa漢z", row[1], row[2]), row[3],
						name .. ": from " .. tostring(row[1]) .. " to " .. tostring(row[2]))
				end
				helpers.assert_eq(text.utf8_sub("", 1, 1), "", name .. ": empty text")
				helpers.assert_eq(text.utf8_sub(15, 1, 1), "", name .. ": a number is no text")
				helpers.assert_eq(text.utf8_sub(nil, 1, 1), "", name .. ": nil")
			end)
		end)

		helpers.it("utf8_sub returns nothing when a boundary cannot be resolved", function()
			for label, offset in pairs({ raising = raises, silent = finds_nothing }) do
				local text = load_under(host_library({ offset = offset }))
				helpers.assert_eq(text.utf8_sub("abc", 1, 3), "", label .. ": start boundary")
				local end_only = load_under(host_library({ offset = function(s, n)
					if n == 1 then return 1 end
					-- The byte position 3 stays plausible for a caller ignoring the failure.
					if label == "raising" then error(3, 0) end
					return offset(s, n)
				end }))
				helpers.assert_eq(end_only.utf8_sub("abc", 1, 1), "", label .. ": end boundary")
				helpers.assert_eq(end_only.utf8_sub("abc", 1, 3), "abc",
					label .. ": the end of the text needs no boundary lookup")
			end
		end)
	end)
end

--- Byte prefixes that never cut a character.
--- @param helpers table Driver test API.
local function register_prefixes(helpers)
	helpers.describe("text_utils: byte prefixes", function()
		helpers.it("utf8_byte_prefix backs up over the first and last continuation bytes", function()
			on_both(function(text, name)
				-- U+2000 is E2 80 80 and ÿ is C3 BF: both ends of the continuation range.
				for _, row in ipairs({
					{ "a\226\128\128b", 2, "a" }, { "a\226\128\128b", 3, "a" }, { "a\226\128\128b", 4, "a\226\128\128" },
					{ "a\195\191b", 2, "a" }, { "a\195\191b", 3, "a\195\191" },
					{ "\195\191b", 1, "" }, { "\195\191b", 0, "" }, { "éa", 99, "éa" }, { "a\255b", 2, "a\255" },
					-- Malformed text keeps its raw prefix, even cut before a continuation byte.
					{ "a\255\128b", 2, "a\255" },
				}) do
					helpers.assert_eq(text.utf8_byte_prefix(row[1], row[2]), row[3],
						name .. ": " .. string.format("%q within %d bytes", row[1], row[2]))
				end
			end)
			local lax = load_under(host_library({ len = function(s) return #s end }))
			helpers.assert_eq(lax.utf8_byte_prefix("éa", 1), "",
				"the boundary is judged strictly even when the host length is lax")
		end)

		helpers.it("utf8_byte_prefix reads no further than a complete prefix", function()
			local text, prefix = ("é"):rep(LONG_RUN), nil
			local cost = Instructions.of(function() prefix = Copies.host.utf8_byte_prefix(text, 2) end)
			helpers.assert_eq(prefix, "é")
			helpers.assert_true(cost < LONG_RUN, "less than one instruction a character: " .. cost)
		end)

		helpers.it("utf8_byte_prefix names the argument it refuses", function()
			on_both(function(text, name)
				for _, row in ipairs({
					{ 5, 1, "UTF-8 byte prefix requires a string" },
					{ "abc", "1", "UTF-8 byte prefix requires a nonnegative integer budget" },
					{ "abc", -1, "UTF-8 byte prefix requires a nonnegative integer budget" },
					{ "abc", 1.5, "UTF-8 byte prefix requires a nonnegative integer budget" },
				}) do
					local failure = helpers.assert_throws(function() text.utf8_byte_prefix(row[1], row[2]) end)
					-- assert prefixes its own position, which is no part of the promise.
					helpers.assert_eq((failure:gsub("^.-:%d+: ", "", 1)), row[3], name)
				end
			end)
		end)
	end)
end

--- The replaced end of a buffer.
--- @param helpers table Driver test API.
local function register_tail(helpers)
	helpers.describe("text_utils: replace_utf8_tail", function()
		helpers.it("splices whole characters and gives no refusal", function()
			on_both(function(text, name)
				for _, row in ipairs({
					{ "éa漢", 1, "ü", "éaü" }, { "éa漢", 2, "", "é" }, { "éa漢", 3, "ü", "ü" },
					{ "éa漢", 0, "ü", "éa漢ü" }, { "", 0, "ü", "ü" }, { "", 0, "", "" }, { "éa", 1.0, "", "é" },
				}) do
					local buffer, refusal = text.replace_utf8_tail(row[1], row[2], row[3])
					helpers.assert_eq(buffer, row[4], name .. ": " .. row[1] .. " minus " .. row[2])
					helpers.assert_nil(refusal, name .. ": an accepted splice has no refusal")
				end
			end)
		end)

		helpers.it("refuses with the exact reason and no buffer", function()
			local count_refusal = "delete count must be a non-negative integer"
			on_both(function(text, name)
				for _, row in ipairs({
					{ 5, 0, "", "buffer must be a string" }, { nil, 0, "", "buffer must be a string" },
					{ "a", 0, 5, "replacement must be a string" }, { "a", 0, nil, "replacement must be a string" },
					{ "a", "1", "", count_refusal }, { "a", nil, "", count_refusal },
					{ "a", -1, "", count_refusal }, { "a", 0.5, "", count_refusal }, { "a", 0 / 0, "", count_refusal },
					{ "a\255", 1, "", "buffer is not valid UTF-8" }, { "a", 1, "\255", "replacement is not valid UTF-8" },
					{ "éa", 3, "", "delete count exceeds buffer codepoint length" },
				}) do
					local buffer, refusal = text.replace_utf8_tail(row[1], row[2], row[3])
					helpers.assert_eq(buffer, nil, name .. ": a refusal returns no buffer")
					helpers.assert_eq(refusal, row[4], name)
				end
			end)
		end)

		helpers.it("turns a failure of the host library into a refusal", function()
			local function refusal_with(overrides, ...)
				local buffer, refusal = load_under(host_library(overrides)).replace_utf8_tail(...)
				helpers.assert_eq(buffer, nil, "a refusal returns no buffer")
				return refusal
			end
			helpers.assert_eq(refusal_with({ len = raises }, "ab", 1, "c"), "buffer is not valid UTF-8")
			helpers.assert_eq(refusal_with({ len = function(s)
				if s == "c" then raises() end
				return #s
			end }, "ab", 1, "c"), "replacement is not valid UTF-8")
			for _, offset in ipairs({ raises, finds_nothing }) do
				helpers.assert_eq(refusal_with({ offset = offset }, "ab", 1, "c"),
					"buffer tail boundary could not be resolved")
				local text = load_under(host_library({ offset = offset }))
				helpers.assert_eq(text.replace_utf8_tail("ab", 2, "c"), "c", "deleting everything needs no boundary")
				helpers.assert_eq(text.replace_utf8_tail("ab", 0, "c"), "abc", "deleting nothing needs no boundary")
			end
		end)
	end)
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_slices(helpers)
	register_prefixes(helpers)
	register_tail(helpers)
end

return M
