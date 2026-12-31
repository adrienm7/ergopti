--- tests/unit/hotstrings/engine/engine/test_word_reset_focus_change.lua

--- ==============================================================================
--- MODULE: Word Reset Focus Change — Unit Tests (Linux)
--- DESCRIPTION:
--- What a change of window, of field or of title does to the word being typed:
--- keep it, start another one, or empty the buffer at an unknown position.
--- The privacy and admission probes run only when the answer depends on them.
--- ==============================================================================

local helpers = require("tests.helpers")

-- A browser retitles its window while its address bar is typed in. Emptying
-- the buffer there lost « ab » of « abc★ », which then did not expand
-- (maintainer report of 2026-12-09); Tab, Shift+Tab, Return, a click and
-- another window still start a word.
helpers.describe("word reset: what a focus change does to the word", function()
	local WordReset = require("hotstrings.engine.word_reset")

	--- Builds a focus change whose probes record that they ran.
	--- @param moved boolean
	--- @param navigated boolean
	--- @param protected boolean
	--- @param admitted boolean
	--- @return table change, table probed
	local function change(moved, navigated, protected, admitted)
		local probed = {}
		return {
			moved = moved, navigated = navigated,
			protected = function() probed.protected = true; return protected end,
			admitted = function() probed.admitted = true; return admitted, admitted and "field" or "closed" end,
		}, probed
	end

	helpers.it("a retitle of an admitted field keeps the word (same-window-retitle-keeps-word)", function()
		helpers.assert_eq(WordReset.focus_change_effect(change(false, false, false, true)), "kept")
	end)

	helpers.it("another window or a navigation starts a word without probing the field", function()
		for _, case in ipairs({ { true, false }, { false, true }, { true, true } }) do
			local c, probed = change(case[1], case[2], false, true)
			helpers.assert_eq(WordReset.focus_change_effect(c), "word_start")
			helpers.assert_nil(probed.protected, "no privacy probe for a word start")
			helpers.assert_nil(probed.admitted, "no admission probe for a word start")
		end
	end)

	helpers.it("a retitle into a protected or unadmitted field empties the buffer at an unknown start", function()
		helpers.assert_eq(WordReset.focus_change_effect(change(false, false, true, true)), "unknown_start")
		helpers.assert_eq(WordReset.focus_change_effect(change(false, false, false, false)), "unknown_start")
	end)

	helpers.it("refuses a change without its probes", function()
		local ok, err = pcall(WordReset.focus_change_effect, { moved = false, navigated = false })
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("protected and admitted probes", 1, true) ~= nil, "names the probes")
	end)
end)
