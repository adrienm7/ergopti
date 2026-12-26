--- tests/unit/hotstrings/engine/matcher/instance/test_end_character_paths.lua

--- ==============================================================================
--- MODULE: Immediate Entries Against End-Character Entries (shared)
--- DESCRIPTION:
--- What a key types when both paths claim it: final entries holding an immediate
--- one back, the no-break space of French punctuation, and masks.
--- ==============================================================================

local helpers = require("tests.helpers")
local Drive = require("tests.support.hotstrings.matcher_drive")

local auto, ending, NBSP = Drive.auto, Drive.ending, Drive.NBSP

helpers.describe("shared.matcher: a final end entry of higher priority", function()
	local final = { priority = 1, final_result = true }

	helpers.it("holds back an immediate entry of the same length", function()
		local engine = Drive.engine({ auto("ab", "now"), ending("ab", "later", final) })
		helpers.assert_nil(Drive.type(engine, "ab"))
		helpers.assert_eq(Drive.type(engine, " ").replacement, "later")
	end)

	helpers.it("holds nothing back at the same priority", function()
		local engine = Drive.engine({ auto("ab", "now"), ending("ab", "later", { final_result = true }) })
		helpers.assert_eq(Drive.type(engine, "ab").replacement, "now")
	end)

	helpers.it("holds nothing back when it cannot fire in this place", function()
		local word = { priority = 1, final_result = true, is_word = true }
		local engine = Drive.engine({ auto("ab", "now"), ending("ab", "later", word) })
		helpers.assert_eq(Drive.type(engine, "xab").replacement, "now")
	end)
end)

helpers.describe("shared.matcher: the space before an end character", function()
	helpers.it("belongs to a colon or a semicolon only", function()
		local engine = Drive.engine({ ending("ab", "X") })
		helpers.assert_nil(Drive.type(engine, "ab" .. NBSP .. "!"))
	end)

	helpers.it("is never itself a trigger before a colon", function()
		local engine = Drive.engine({ ending(NBSP, "X") })
		helpers.assert_nil(Drive.type(engine, NBSP .. ";"))
	end)
end)

helpers.describe("shared.matcher: an end-character mask over a shorter hotstring", function()
	local catalogue = { auto("ab", "XY"), ending("abc", "abc") }

	--- The result of the key that completes the mask.
	local function restored(typed)
		local engine = Drive.engine(catalogue)
		local last = Drive.type(engine, typed)
		return last, engine
	end

	helpers.it("types the letters back in place of the shorter one's text", function()
		local last, engine = restored("abc ")
		helpers.assert_eq(last.replacement, "abc ")
		helpers.assert_eq(last.typed_trigger, "abc ")
		helpers.assert_eq(last.trigger, "abc")
		helpers.assert_eq(last.backspace_count, 4)
		helpers.assert_eq(last.end_char, false)
		helpers.assert_eq(last.consume_terminator, false)
		helpers.assert_eq(last.is_private, false)
		helpers.assert_eq(last.no_undo, true)
		helpers.assert_eq(last.expander_gap_ms, 0)
		helpers.assert_eq(engine:current_buffer(), "abc ")
	end)

	helpers.it("counts the no-break space of a typographic semicolon", function()
		local _, engine = restored("abc")
		local last = Drive.key(engine, NBSP .. ";", { is_terminator = true })
		engine:apply_expansion(last)
		helpers.assert_eq(last.replacement, "abc" .. NBSP .. ";")
		helpers.assert_eq(last.backspace_count, 5)
		helpers.assert_eq(engine:current_buffer(), "abc" .. NBSP .. ";")
	end)
end)
