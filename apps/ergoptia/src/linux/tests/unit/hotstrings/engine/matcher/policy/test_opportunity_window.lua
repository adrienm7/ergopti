--- tests/unit/hotstrings/engine/matcher/policy/test_opportunity_window.lua

--- ==============================================================================
--- MODULE: Missed Opportunity, the Text It Reads (shared)
--- DESCRIPTION:
--- Only what the user typed by hand may be called a missed hotstring, closing
--- marks included up to their bound.
--- ==============================================================================

local helpers = require("tests.helpers")
local Opportunity = require("hotstrings.engine.matcher.opportunity")

local function index_of(trigger, output, min_saved, max_closing)
	return Opportunity.build({ { trigger = trigger, output = output, mode = "fold", priority = 0, seq = 1 } },
		min_saved or 2, max_closing or 2)
end

local function typed(index, buffer, hand_typed)
	local found = Opportunity.find(index, buffer, hand_typed, true)
	return found and (found.typed .. "|" .. found.tail .. "|" .. found.erase) or "none"
end

helpers.describe("shared.opportunity: only the hand-typed text", function()
	local word = index_of("lg", "logique")

	helpers.it("never reaches a letter written before the hand-typed run", function()
		helpers.assert_eq(typed(word, "logique ", 8), "logique| |8")
		helpers.assert_eq(typed(word, "logique ", 7), "none")
		helpers.assert_eq(typed(word, " logique ", 7), "none")
		helpers.assert_eq(typed(word, "a logique ", 8), "logique| |8")
	end)

	helpers.it("reads a text that starts where the hand-typed run starts", function()
		helpers.assert_eq(typed(index_of("x", "à ", 1), "à ", 2), "à| |2")
	end)
end)

helpers.describe("shared.opportunity: closing marks after the word", function()
	local word = index_of("lg", "logique")

	helpers.it("passes over as many marks as the bound and no more", function()
		helpers.assert_eq(typed(word, "logique. ", 9), "logique|. |9")
		helpers.assert_eq(typed(word, "logique). ", 10), "logique|). |10")
		helpers.assert_eq(typed(word, "logique)). ", 11), "none")
	end)

	helpers.it("finds the longest text with its marks in a longer hand-typed run", function()
		helpers.assert_eq(typed(word, "one two logique?! ", 18), "logique|?! |10")
	end)
end)
