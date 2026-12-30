--- _shared/tests/lua/core_text/text_utils/characters_contract.lua

--- ==============================================================================
--- MODULE: Text Utilities Characters Contract
--- DESCRIPTION:
--- Pins which utf8 library a load of utils_core.lua binds, and the helpers that
--- count and compare characters, on both libraries whatever the interpreter: no
--- failure of the host's utf8 library reaches a caller.
--- ==============================================================================

local M = {}

local Copies = require("tests.lua.core_text.text_utils.module_copies")
local load_under, host_library, on_both = Copies.load_under, Copies.host_library, Copies.on_both
local raises = Copies.raises

--- The utf8 library a load binds.
--- @param helpers table Driver test API.
local function register_library_choice(helpers)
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
			helpers.assert_eq(Copies.shim.utf8_len("é"), 1, "no host library at all counts through the shim")
		end)
	end)
end

--- Splitting, counting and common prefixes.
--- @param helpers table Driver test API.
local function register_counting(helpers)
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
	end)
end

--- High characters and suffixes.
--- @param helpers table Driver test API.
local function register_searching(helpers)
	helpers.describe("text_utils: high characters and suffixes", function()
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
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_library_choice(helpers)
	register_counting(helpers)
	register_searching(helpers)
end

return M
