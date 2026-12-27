--- tests/unit/keyboard/engine/text_and_network/test_composed_text_boundaries.lua

--- ==============================================================================
--- MODULE: Composed Text Boundaries (macOS)
--- DESCRIPTION:
--- One Backspace, or one Left arrow, crosses a whole composed character. A
--- wrong count here moves the caret into the user's text, so the edges of every
--- range that joins the character before it are pinned on both sides.
---
--- COVERAGE:
--- 1. The first and last code point of each joining range, and their outer
---    neighbors, which stand on their own.
--- 2. Flags pair by two, a line end is one step, and a joiner binds what
---    follows it.
--- 3. The start of the last composed character, in bytes.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Composed = require("keyboard.engine.composed_text")

local char = utf8.char
local ACUTE, JOINER = char(0x0301), char(0x200D)
-- The first and last halves a flag is made of.
local FLAG_A, FLAG_Z = char(0x1F1E6), char(0x1F1FF)

helpers.describe("Composed text boundaries", function()
	helpers.it("joins exactly the marks, selectors, tones and tags to what precedes them", function()
		local ranges = {
			{ 0x0300, 0x036F }, { 0x1AB0, 0x1AFF }, { 0x1DC0, 0x1DFF }, { 0x20D0, 0x20FF },
			{ 0xFE20, 0xFE2F }, { 0xFE00, 0xFE0F }, { 0xE0100, 0xE01EF }, { 0x1F3FB, 0x1F3FF },
			{ 0xE0020, 0xE007F }, { 0x200D, 0x200D },
		}
		for _, range in ipairs(ranges) do
			for code, steps in pairs({ [range[1]] = 1, [range[2]] = 1, [range[1] - 1] = 2, [range[2] + 1] = 2 }) do
				local text, name = "a" .. char(code), string.format("U+%04X", code)
				helpers.assert_eq(Composed.count(text), steps, name)
				helpers.assert_eq(Composed.last_start(text), steps, name)
			end
		end
	end)

	helpers.it("counts the cursor steps of a text and finds where the last one starts", function()
		local cases = {
			{ "", 0, nil }, { "a", 1, 1 }, { "abc", 3, 3 },
			-- Nothing precedes the first mark: it is a step of its own.
			{ ACUTE, 1, 1 }, { ACUTE .. "a", 2, 3 }, { "ae" .. ACUTE .. ACUTE, 2, 2 },
			-- A line end is one step only in the order a file writes it.
			{ "\r\n", 1, 1 }, { "a\r\n", 2, 2 }, { "\n\r", 2, 2 }, { "\r\r", 2, 2 }, { "a\n", 2, 2 },
			{ "\r\v", 2, 2 }, { "\14\n\r", 3, 3 },
			-- A joiner binds the character after it.
			{ "a" .. JOINER .. "b", 1, 1 }, { "a" .. JOINER .. "bc", 2, 6 },
		}
		for index, case in ipairs(cases) do
			helpers.assert_eq(Composed.count(case[1]), case[2], "count of case " .. index)
			helpers.assert_eq(Composed.last_start(case[1]), case[3], "last start of case " .. index)
		end
	end)

	helpers.it("pairs the halves of a flag by two, and no other neighbor", function()
		local before, after = char(0x1F1E5), char(0x1F200)
		local cases = {
			{ FLAG_A, 1 }, { FLAG_A .. FLAG_Z, 1 }, { FLAG_Z .. FLAG_A, 1 }, { FLAG_A .. FLAG_A, 1 },
			{ FLAG_Z .. FLAG_Z, 1 }, { FLAG_A .. FLAG_Z .. FLAG_A, 2 }, { FLAG_A:rep(4), 2 }, { FLAG_Z:rep(5), 3 },
			{ FLAG_A .. before, 2 }, { FLAG_A .. after, 2 }, { before .. FLAG_A, 2 }, { after .. FLAG_Z, 2 },
			{ before .. before, 2 }, { after .. after, 2 },
			-- A letter, or an outer neighbor, between two halves ends the first one.
			{ FLAG_A .. "a" .. FLAG_A, 3 }, { FLAG_A .. before .. FLAG_A, 3 }, { FLAG_A .. after .. FLAG_A, 3 },
			{ "a" .. FLAG_A .. FLAG_Z .. "b", 3 },
			-- The approximation ignores a mark laid on the first half.
			{ FLAG_A .. ACUTE .. FLAG_Z, 1 },
		}
		for index, case in ipairs(cases) do
			helpers.assert_eq(Composed.count(case[1]), case[2], "case " .. index)
		end
	end)

	helpers.it("raises on bytes that are no text, for its caller to refuse", function()
		helpers.assert_eq((pcall(Composed.count, "a\255")), false)
		helpers.assert_eq((pcall(Composed.last_start, "a\255")), false)
	end)
end)
