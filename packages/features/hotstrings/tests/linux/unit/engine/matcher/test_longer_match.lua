--- tests/unit/hotstrings/engine/matcher/test_longer_match.lua

--- ==============================================================================
--- MODULE: The Longer Hotstring Wins (shared)
--- DESCRIPTION:
--- « ab » waits while « abc » can still be typed over it: which longer entries are
--- still possible after a completed one, from the text alone, and which of two
--- entries completing on one key wins.
--- ==============================================================================

local helpers = require("tests.helpers")
local Longer = require("hotstrings.engine.matcher.longer_match")
local AppGate = require("hotstrings.engine.matcher.app_gate")

local function entry(trigger, fields)
	local mapping = { trigger = trigger, tlen = 0, auto_expand = true, priority = 0 }
	for _ in trigger:gmatch("[%z\1-\127\194-\244][\128-\191]*") do mapping.tlen = mapping.tlen + 1 end
	for key, value in pairs(fields or {}) do mapping[key] = value end
	return mapping
end

local function chars(text)
	local out = {}
	for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = char end
	return out
end

--- Whether a longer entry than `short` is still expected over `typed`.
local function expected(entries, short, typed, covered, boundary, allowed)
	local catalogue = {}
	return Longer.expected(catalogue, function(visit)
		for _, mapping in ipairs(entries) do visit(mapping) end
	end, short, chars(typed), covered, boundary, allowed)
end

helpers.describe("shared.longer_match: what can still be typed over a completed entry", function()
	local ab, abc = entry("ab"), entry("abc")

	helpers.it("expects the longer entry that starts with the completed one", function()
		helpers.assert_eq(expected({ ab, abc }, ab, "ab", 2, true), true)
		helpers.assert_eq(expected({ ab }, ab, "ab", 2, true), false)
		helpers.assert_eq(expected({ ab, entry("xy") }, ab, "ab", 2, true), false)
	end)

	helpers.it("expects a longer entry that holds the completed one in its middle", function()
		local cab = entry("cabd")
		helpers.assert_eq(expected({ ab, cab }, ab, "cab", 2, true), true)
		helpers.assert_eq(expected({ ab, cab }, ab, "xab", 2, true), false)
		helpers.assert_eq(expected({ ab, cab }, ab, "ab", 2, true), false)
	end)

	helpers.it("finds a later occurrence inside the same longer trigger", function()
		local longer = entry("abxabz")
		helpers.assert_eq(expected({ ab, longer }, ab, "abxab", 2, true), true)
	end)

	helpers.it("names the right owner of a match wherever it sits in the catalogue", function()
		local entries = { entry("qq"), entry("rr"), entry("ss"), entry("tt"), ab, entry("uu"), abc, entry("vv") }
		helpers.assert_eq(expected(entries, ab, "ab", 2, true), true)
		local first = { abc, entry("qq"), entry("rr"), ab }
		helpers.assert_eq(expected(first, ab, "ab", 2, true), true)
		local last = { ab, entry("qq"), entry("rr"), abc }
		helpers.assert_eq(expected(last, ab, "ab", 2, true), true)
	end)

	helpers.it("never expects an entry of the same length", function()
		local twin = entry("ab", { auto_expand = false })
		helpers.assert_eq(expected({ ab, twin }, ab, "ab", 2, true), false)
	end)

end)

helpers.describe("shared.longer_match: which longer entry is still open", function()
	local ab, abc = entry("ab"), entry("abc")

	helpers.it("still waits for the end character of an entry typed whole", function()
		local waiting = entry("abc", { auto_expand = false })
		helpers.assert_eq(expected({ ab, waiting }, ab, "abc", 3, true), true)
		helpers.assert_eq(expected({ ab, abc }, ab, "abc", 3, true), false)
		local macos = entry("abc", { auto_expand = false, auto = true })
		helpers.assert_eq(expected({ ab, macos }, ab, "abc", 3, true), false)
	end)

	helpers.it("drops a longer entry once more than it was typed", function()
		local waiting = entry("abc", { auto_expand = false })
		helpers.assert_eq(expected({ ab, waiting }, ab, "abcd", 4, true), false)
	end)

	helpers.it("compares the letters as typed for an exact entry, folded otherwise", function()
		helpers.assert_eq(expected({ ab, abc }, ab, "AB", 2, true), true)
		local exact = entry("Abc", { match_mode = "exact" })
		helpers.assert_eq(expected({ ab, exact }, ab, "Ab", 2, true), true)
		helpers.assert_eq(expected({ ab, exact }, ab, "ab", 2, true), false)
	end)

	helpers.it("asks a whole-word entry to start a word", function()
		local word = entry("cabd", { is_word = true })
		helpers.assert_eq(expected({ ab, word }, ab, "cab", 2, true), true)
		helpers.assert_eq(expected({ ab, word }, ab, "cab", 2, false), false)
		helpers.assert_eq(expected({ ab, word }, ab, "cab", 2, nil), false)
		helpers.assert_eq(expected({ ab, word }, ab, " cab", 2, false), true)
		helpers.assert_eq(expected({ ab, word }, ab, "xcab", 2, true), false)
		local anywhere = entry("cabd")
		helpers.assert_eq(expected({ ab, anywhere }, ab, "xcab", 2, false), true)
	end)

	helpers.it("leaves out an entry the driver or the application refuses", function()
		helpers.assert_eq(expected({ ab, abc }, ab, "ab", 2, true, function() return false end), false)
		helpers.assert_eq(expected({ ab, abc }, ab, "ab", 2, true, function(m) return m == abc end), true)
		AppGate.set_personal_only(true)
		local blocked = expected({ ab, abc }, ab, "ab", 2, true)
		AppGate.set_personal_only(false)
		helpers.assert_eq(blocked, false)
	end)

	helpers.it("indexes a catalogue once and answers the same again", function()
		local catalogue, walks = {}, 0
		local function each(visit)
			walks = walks + 1
			visit(ab)
			visit(abc)
		end
		for _ = 1, 3 do
			helpers.assert_eq(Longer.expected(catalogue, each, ab, chars("ab"), 2, true), true)
		end
		helpers.assert_eq(walks, 1)
	end)
end)

helpers.describe("shared.longer_match: two entries completing on one key", function()
	helpers.it("prefers the longer trigger, then the higher priority, else neither", function()
		local long, short = entry("abc"), entry("bc", { priority = 9 })
		helpers.assert_eq(Longer.outranks(long, short), true)
		helpers.assert_eq(Longer.outranks(short, long), false)
		local high = entry("bc", { priority = 2 })
		helpers.assert_eq(Longer.outranks(short, high), true)
		helpers.assert_eq(Longer.outranks(high, short), false)
		helpers.assert_nil(Longer.outranks(high, entry("xy", { priority = 2 })))
	end)
end)
