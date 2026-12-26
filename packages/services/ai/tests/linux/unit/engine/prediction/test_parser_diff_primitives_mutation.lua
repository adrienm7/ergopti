--- tests/unit/ai/engine/prediction/test_parser_diff_primitives_mutation.lua

--- ==============================================================================
--- MODULE: Parser Alignment Primitives Pins
--- DESCRIPTION:
--- Pins the edges of the text primitives and the alignment of
--- _shared/ai/engine/api/parser_diff.lua: empty, blank and malformed text, the
--- token classes a substitution may cross, and where a correction may start.
--- ==============================================================================

local helpers = require("tests.helpers")

local Diff = require("ai.engine.api.parser_diff")

local MALFORMED = "\255"

--- @return table ops Operations as "type:typed>corrected" strings.
--- @return table kept Tokens of the kept text.
--- @return boolean ambiguous
local function align(typed, corrected, tail, is_rewrite)
	local ops, kept, ambiguous = Diff.token_diff_ops(typed, corrected, { remaining = 1000000 }, tail or "",
		is_rewrite == true)
	local out = {}
	for index, op in ipairs(ops) do
		out[index] = string.format("%s:%s>%s", op.type, op.t1 or "", op.t2 or "")
	end
	return out, kept, ambiguous
end





-- ============================================
-- ============================================
-- ======= 1/ Text primitives =================
-- ============================================
-- ============================================

helpers.describe("parser_diff primitives", function()
	helpers.it("never calls empty or malformed text spacing", function()
		helpers.assert_eq(Diff.is_spacing_only(""), false)
		helpers.assert_eq(Diff.is_spacing_only(MALFORMED), false)
		helpers.assert_eq(Diff.is_spacing_only(" " .. Diff.NBSP), true)
		helpers.assert_eq(Diff.is_spacing_only(" a"), false)
	end)

	helpers.it("gives the whole of a blank text as its trailing spacing", function()
		helpers.assert_eq(Diff.trailing_spacing(" "), " ")
		helpers.assert_eq(Diff.trailing_spacing(" " .. Diff.NNBSP), " " .. Diff.NNBSP)
		helpers.assert_eq(Diff.trailing_spacing("a"), "")
		helpers.assert_eq(Diff.trailing_spacing(MALFORMED), "")
	end)

	helpers.it("strips a blank text to nothing from either side", function()
		for _, blank in ipairs({ " ", "  ", Diff.NBSP }) do
			helpers.assert_eq(Diff.strip_leading_spacing(blank), "")
			helpers.assert_eq(Diff.strip_trailing_spacing(blank), "")
		end
		helpers.assert_eq(Diff.strip_leading_spacing(MALFORMED), "")
		helpers.assert_eq(Diff.strip_trailing_spacing(MALFORMED), "")
	end)

	helpers.it("strips a bullet and its spacing, and touches nothing without a bullet", function()
		helpers.assert_eq(Diff.strip_bullet_prefix("  x"), "  x")
		helpers.assert_eq(Diff.strip_bullet_prefix("- x"), "x")
		helpers.assert_eq(Diff.strip_bullet_prefix("- "), "")
		helpers.assert_eq(Diff.strip_bullet_prefix("•*  x y "), "x y ")
	end)
end)





-- ============================================
-- ============================================
-- ======= 2/ Alignment =======================
-- ============================================
-- ============================================

helpers.describe("parser_diff alignment", function()
	helpers.it("never substitutes a token of another class", function()
		for _, case in ipairs({
			{ ",a,", ",.,", "ins:>.", "del:a>" },
			{ ",a,", ", ,", "ins:> ", "del:a>" },
			{ ", ,", ",a,", "ins:>a", "del: >" },
		}) do
			helpers.assert_eq(align(case[1], case[2], "", true), { "equal:,>,", case[3], case[4], "equal:,>," },
				case[1] .. " to " .. case[2])
		end
	end)

	helpers.it("prices the whole text when the model was given no narrower tail", function()
		local ops, kept, ambiguous = align("hello world", "there", "")
		helpers.assert_eq(ambiguous, true)
		helpers.assert_eq(#kept + #ops > 0, true)
	end)

	helpers.it("does not place an insertion after the last word, before its trailing space", function()
		local ops, kept = align("hi ", "!")
		helpers.assert_eq(kept, {})
		helpers.assert_eq(ops, { "ins:>!", "del:hi>", "del: >" })
	end)

	helpers.it("places a correction of a blank text after it", function()
		local ops, kept = align(" ", "x")
		helpers.assert_eq(kept, { " " })
		helpers.assert_eq(ops, { "ins:>x" })
	end)

	helpers.it("lets a correction start right before the last word", function()
		local ops, kept = align("ab cd ef ", "-ef ")
		helpers.assert_eq(kept, { "ab", " ", "cd", " " })
		helpers.assert_eq(ops, { "ins:>-", "equal:ef>ef", "equal: > " })
	end)
end)





-- ============================================
-- ============================================
-- ======= 3/ A coercing UTF-8 library ========
-- ============================================
-- ============================================

helpers.describe("parser_diff on a Lua 5.3 style UTF-8 library", function()
	--- Loads the module over a library that, as the native one does, measures a
	--- number as its digits and raises while walking malformed bytes.
	local function with_native_like_utf8(body)
		local compat = require("core.lifecycle.engine.compat.utf8")
		local saved, saved_module = rawget(_G, "utf8"), package.loaded["ai.engine.api.parser_diff"]
		rawset(_G, "utf8", {
			len = function(value) return compat.len(tostring(value)) end,
			offset = compat.offset,
			char = compat.char,
			codes = function(value)
				assert(compat.len(value), "invalid UTF-8 code")
				return compat.codes(value)
			end,
		})
		package.loaded["ai.engine.api.parser_diff"] = nil
		local ok, err = pcall(function() body(require("ai.engine.api.parser_diff")) end)
		rawset(_G, "utf8", saved)
		package.loaded["ai.engine.api.parser_diff"] = saved_module
		if not ok then error(err, 0) end
	end

	helpers.it("refuses a number and malformed bytes without raising", function()
		with_native_like_utf8(function(fresh)
			helpers.assert_nil(fresh.strict_utf8_length(12))
			helpers.assert_nil(fresh.get_chars(MALFORMED))
			helpers.assert_eq(fresh.get_chars("é"), { "é" })
		end)
	end)
end)
