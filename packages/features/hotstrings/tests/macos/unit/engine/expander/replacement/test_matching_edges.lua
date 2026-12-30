--- tests/unit/hotstrings/engine/expander/replacement/test_matching_edges.lua

--- ==============================================================================
--- MODULE: What Matches and What Does Not
--- DESCRIPTION:
--- The edges of the matching rules: entries that cannot fire, the claim a final
--- unchanged text makes on the next end character, typographic spacing, and the
--- codepoints a magic-key action covers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local STAR = Ledger.STAR
local NNBSP, NBSP = "\u{202F}", "\u{00A0}"
local eq, entry = helpers.assert_eq, Ledger.entry

--- Whether the entry for `trigger` fires on `chars` over `buffer`.
local function ends(w, mapping, buffer, chars)
	w.state.buffer = buffer
	return (w.expander.try_terminator_expand(mapping, chars, 1, false))
end

helpers.describe("entries that cannot fire", function()
	helpers.it("answers nothing for an entry without a usable length", function()
		Ledger.with(function(w)
			helpers.assert_nil(w.expander.would_fire({}, "a"))
			helpers.assert_nil(w.expander.would_fire({ tlen = 0, trigger = "", plain_repl = "x", repl = "x",
				match_mode = "exact" }, "ab"))
		end)
	end)

	helpers.it("does not fire on an end character for no entry or a half-built one", function()
		Ledger.with(function(w)
			w.add("ab", "xyz", {})
			eq(ends(w, nil, "ab ", " "), false)
			local half = {}
			for key, value in pairs(entry(w, "ab")) do half[key] = value end
			half.trigger_bytes = nil
			eq(ends(w, half, "ab ", " "), false)
		end)
	end)

	helpers.it("does not fire when the text is shorter than the end character", function()
		Ledger.with(function(w)
			w.add("ab", "xyz", {})
			eq(ends(w, entry(w, "ab"), "ab", STAR), false)
			eq(ends(w, entry(w, "ab"), "ab" .. STAR, STAR), true)
		end)
	end)

	helpers.it("asks the language filter about what stands before the trigger", function()
		Ledger.with(function(w)
			local filter = require("hotstrings.engine.expander.language_filter")
			local asked
			filter.refuses = function(_, buffer, last_byte) asked = buffer:sub(1, last_byte) return false end
			w.add("ab", "xyz", {})
			eq(ends(w, entry(w, "ab"), "one ab ", " "), true)
			eq(asked, "one ")
		end)
	end)
end)

helpers.describe("claim of a final unchanged text", function()
	helpers.it("holds the end character back over at most four bytes of the cap", function()
		for _, case in ipairs({ { "ab", false }, { "wab", false }, { "wxyzab", false }, { "vwxyzab", true },
			{ "b", true }, { "zz", true } }) do
			Ledger.with(function(w)
				w.add("ab", "xyz", {})
				w.state.final_noop_buffer = case[1]
				eq(ends(w, entry(w, "ab"), "ab ", " "), case[2], case[1])
			end)
		end
	end)
end)

helpers.describe("claim of a one-letter text", function()
	helpers.it("holds the end character back too", function()
		Ledger.with(function(w)
			w.add("b", "xyz", {})
			w.state.final_noop_buffer = "b"
			eq(ends(w, entry(w, "b"), "b ", " "), false)
		end)
	end)
end)

helpers.describe("typographic space before an end character", function()
	helpers.it("belongs to the delimiter for a colon or semicolon only", function()
		for _, case in ipairs({ { ":", true }, { ";", true }, { " ", false }, { ",", false } }) do
			Ledger.with(function(w)
				w.add("ab", "xyz", {})
				eq(ends(w, entry(w, "ab"), "ab" .. NNBSP .. case[1], case[1]), case[2], case[1])
			end)
		end
	end)

	helpers.it("is not a trigger of its own when nothing stands before it", function()
		for _, space in ipairs({ NNBSP, NBSP }) do
			Ledger.with(function(w)
				w.add(space, "xyz", {})
				eq(ends(w, entry(w, space), space .. ":", ":"), false)
			end)
		end
	end)
end)

helpers.describe("codepoints a magic-key action covers", function()
	helpers.it("counts the trigger, the key and a typographic space", function()
		for _, case in ipairs({ { STAR, "ab", 3 }, { ":", "ab", 3 }, { ":", "ab" .. NNBSP, 4 },
			{ ":", "ab" .. NBSP, 4 } }) do
			Ledger.with(function(w)
				w.state.magic_key = case[1]
				w.add("ab", "xyz", {})
				local resolution = w.expander.resolve_magic_action(case[2])
				eq(resolution.winner.covers, case[3], case[1] .. " after " .. case[2])
			end)
		end
	end)
end)
