--- _shared/tests/lua/core_text/text_utils_utf8_contract.lua

--- ==============================================================================
--- MODULE: Text Utilities UTF-8 Contract
--- DESCRIPTION:
--- Pins the character helpers of _shared/core/text/engine/utils_core.lua on both
--- Lua runners: which utf8 library a load binds, exact character ranges, exact
--- refusals, and the promise that no failure of the host's utf8 library reaches
--- a caller. Private copies are loaded under a controlled `utf8` global, so both
--- libraries are exercised whatever the interpreter.
--- ==============================================================================

local M = {}

local MODULE = "core.text.engine.utils_core"
local Compat = require("core.lifecycle.engine.compat.utf8")

--- Loads a private copy of the module while `utf8` holds the given value, and
--- leaves the global and the package cache as it found them.
--- @param library any Value of the `utf8` global during the load.
--- @return table The private module copy.
local function load_under(library)
	local saved_library, saved_module = rawget(_G, "utf8"), package.loaded[MODULE]
	rawset(_G, "utf8", library)
	package.loaded[MODULE] = nil
	local ok, result = pcall(require, MODULE)
	package.loaded[MODULE] = saved_module
	rawset(_G, "utf8", saved_library)
	if not ok then error(result, 0) end
	return result
end

--- Builds a complete utf8 library with some functions replaced.
--- @param overrides table Function name to replacement.
--- @return table library
local function host_library(overrides)
	local library = {}
	for _, name in ipairs({ "len", "offset", "codes", "char", "codepoint" }) do
		library[name] = overrides[name] or Compat[name]
	end
	return library
end

-- The raised value is the number 1: it would pass for a length or a byte
-- position in a caller that ignored the failure flag of its protected call.
local function raises() error(1, 0) end
local function finds_nothing() return nil end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	-- Both libraries: the interpreter's own (native on Lua 5.4, the installed shim
	-- on LuaJIT) and the shim, which a load without a utf8 global must fall back to.
	local COPIES = { host = load_under(rawget(_G, "utf8")), shim = load_under(nil) }

	--- Runs a check against each library.
	local function on_both(check)
		for name, text in pairs(COPIES) do check(text, name) end
	end

	helpers.describe("text_utils: utf8 library choice", function()
		helpers.it("a load binds the host utf8 library only when it is complete", function()
			local function forty_two() return 42 end
			local complete = load_under(host_library({ len = forty_two }))
			helpers.assert_eq(complete.utf8_len("abc"), 42, "a complete host library is the one used")

			for label, partial in pairs({
				["without offset"] = { len = forty_two },
				["without len"] = { offset = forty_two },
				["that is no table"] = "utf8",
				["that is a function"] = forty_two,
			}) do
				local text = load_under(partial)
				helpers.assert_eq(text.utf8_len("é"), 1, "a host library " .. label .. " counts through the shim")
				helpers.assert_eq(text.utf8_sub("éa", 2, 2), "a", "a host library " .. label .. " slices through the shim")
			end
			helpers.assert_eq(COPIES.shim.utf8_len("é"), 1, "no host library at all counts through the shim")
		end)
	end)

	helpers.describe("text_utils: characters, lengths and prefixes", function()
		helpers.it("utf8_chars returns the characters before the first malformed byte", function()
			on_both(function(text, name)
				helpers.assert_eq(text.utf8_chars("aé漢😀"), { "a", "é", "漢", "😀" }, name)
				helpers.assert_eq(text.utf8_chars("aé\255b"), { "a", "é" }, name .. ": malformed tail")
				helpers.assert_eq(text.utf8_chars("\255b"), {}, name .. ": malformed head")
				-- A Lua string function coerces a number; this one promises text only.
				helpers.assert_eq(text.utf8_chars(42), {}, name .. ": a number is no text")
				helpers.assert_eq(text.utf8_chars(nil), {}, name .. ": nil")
			end)
			local broken = load_under(host_library({ codes = raises }))
			helpers.assert_eq(broken.utf8_chars("abc"), {}, "a failing iterator yields no character")
		end)

		helpers.it("utf8_len counts characters, and bytes when the text is malformed", function()
			on_both(function(text, name)
				for _, row in ipairs({ { "", 0 }, { "a", 1 }, { "aé漢😀", 4 }, { "é\255", 3 } }) do
					helpers.assert_eq(text.utf8_len(row[1]), row[2], name)
				end
				helpers.assert_eq(text.utf8_len(42), 0, name .. ": a number has no characters")
				helpers.assert_eq(text.utf8_len(nil), 0, name .. ": nil has no characters")
			end)
			helpers.assert_eq(load_under(host_library({ len = raises })).utf8_len("abc"), 3,
				"a failing length falls back to bytes")
		end)

		helpers.it("get_common_prefix_utf8 counts whole agreeing characters", function()
			on_both(function(text, name)
				for _, row in ipairs({
					{ "abc", "abd", 2 }, { "ab", "abc", 2 }, { "abc", "ab", 2 }, { "éa", "éa", 2 },
					-- é and è share their first byte, which is not a common character.
					{ "aé", "aè", 1 }, { "x", "y", 0 }, { "", "a", 0 }, { "a", "", 0 }, { "", "", 0 },
					-- Malformed bytes end the walk; what already agreed still counts.
					{ "\255", "\255", 0 }, { "aé\255", "aé\255", 2 }, { "aé\255", "aéb", 2 }, { "aéb", "aé\255", 2 },
					{ "aé\128", "aé\128", 2 },
				}) do
					helpers.assert_eq(text.get_common_prefix_utf8(row[1], row[2]), row[3],
						name .. ": " .. string.format("%q and %q", row[1], row[2]))
				end
				helpers.assert_eq(text.get_common_prefix_utf8(5, "5"), 0, name .. ": a number on the left")
				helpers.assert_eq(text.get_common_prefix_utf8("5", 5), 0, name .. ": a number on the right")
				helpers.assert_eq(text.get_common_prefix_utf8(nil, nil), 0, name .. ": nil")
			end)
			helpers.assert_eq(load_under(host_library({ codes = raises })).get_common_prefix_utf8("ab", "ab"), 2,
				"the count does not depend on the host iterator")
		end)

		helpers.it("contains_high_unicode starts right above the basic plane", function()
			on_both(function(text, name)
				for _, row in ipairs({
					{ "", false }, { "é漢", false }, { "\239\191\191", false }, { "\240\144\128\128", true },
					{ "a😀b", true }, { "😀\255", true }, { "a\255", false },
				}) do
					helpers.assert_eq(text.contains_high_unicode(row[1]), row[2],
						name .. ": " .. string.format("%q", row[1]))
				end
				helpers.assert_eq(text.contains_high_unicode(nil), false, name .. ": nil")
			end)
			helpers.assert_eq(load_under(host_library({ codes = raises })).contains_high_unicode("😀"), false,
				"a failing iterator finds nothing")
		end)

		helpers.it("utf8_ends_with compares a whole character suffix", function()
			on_both(function(text, name)
				for _, row in ipairs({
					{ "café", "é", true }, { "café", "café", true }, { "café", "è", false },
					{ "café", "caf", false }, { "é", "aé", false }, { "", "é", false }, { "é", "", false },
					{ "", "", false }, { 15, "5", false }, { "15", 5, false }, { nil, "a", false },
				}) do
					helpers.assert_eq(text.utf8_ends_with(row[1], row[2]), row[3],
						name .. ": " .. tostring(row[1]) .. " ending in " .. tostring(row[2]))
				end
			end)
			helpers.assert_eq(load_under(host_library({ offset = raises })).utf8_ends_with("ab", "ab"), false,
				"a boundary that cannot be resolved is no match")
		end)
	end)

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

	helpers.describe("text_utils: unescape_text", function()
		helpers.it("decodes escapes up to each surrogate boundary", function()
			on_both(function(text, name)
				for _, row in ipairs({
					{ "\\u0041\\u00E9\\u6f22", "Aé漢" }, { "\\uD7FF", "\237\159\191" }, { "\\uE000", "\238\128\128" },
					{ "\\uD800", "\\uD800" }, { "\\uDFFF", "\\uDFFF" }, { "\\udc00\\ud800", "\\udc00\\ud800" },
					{ "\\uD800\\uDC00", "\240\144\128\128" }, { "\\udbff\\udfff", "\244\143\191\191" },
					{ "\\uD83D\\uDE00", "😀" }, { "\\u12", "\\u12" }, { "\\uZZZZ", "\\uZZZZ" },
					{ "l\\'a \\\"b\\\" c\\nd\\te\\/f", "l'a \"b\" c\nd\te/f" }, { "plain", "plain" }, { "", "" },
				}) do
					helpers.assert_eq(text.unescape_text(row[1]), row[2], name .. ": " .. row[1])
				end
				helpers.assert_eq(text.unescape_text(42), "", name .. ": a number is no text")
				helpers.assert_eq(text.unescape_text(nil), "", name .. ": nil")
			end)
			helpers.assert_eq(load_under(host_library({ char = raises })).unescape_text("\\u0041"), "\\u0041",
				"an escape the host cannot encode stays as written")
		end)

		helpers.it("decodes each named and numeric entity, and keeps the others", function()
			local entities = {
				["&"] = { "&amp;" }, ["<"] = { "&lt;" }, [">"] = { "&gt;" }, ['"'] = { "&quot;" },
				["'"] = { "&apos;", "&#39;" }, [" "] = { "&nbsp;", "&#160;" },
				["é"] = { "&eacute;", "&#233;" }, ["è"] = { "&egrave;", "&#232;" }, ["à"] = { "&agrave;", "&#224;" },
				["ç"] = { "&ccedil;", "&#231;" }, ["ê"] = { "&ecirc;", "&#234;" }, ["œ"] = { "&oe;", "&#339;" },
				["\226\128\153"] = { "&rsquo;", "&#8217;" }, ["\226\128\152"] = { "&lsquo;", "&#8216;" },
				["«"] = { "&laquo;", "&#171;" }, ["»"] = { "&raquo;", "&#187;" }, ["…"] = { "&hellip;", "&#8230;" },
			}
			for character, spellings in pairs(entities) do
				for _, entity in ipairs(spellings) do
					helpers.assert_eq(COPIES.host.unescape_text("x" .. entity .. "y"), "x" .. character .. "y", entity)
				end
			end
			helpers.assert_eq(COPIES.host.unescape_text("&unknown; & &amp"), "&unknown; & &amp",
				"an unknown or unfinished entity stays as written")
		end)
	end)
end

return M
