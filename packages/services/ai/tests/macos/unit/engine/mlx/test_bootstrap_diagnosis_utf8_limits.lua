--- tests/unit/ai/engine/mlx/test_bootstrap_diagnosis_utf8_limits.lua

--- ==============================================================================
--- MODULE: Installer Text Limits On Accented Text
--- DESCRIPTION:
--- The installer's lines are bounded before the user reads them. A bound that
--- falls inside an accented letter must leave the letter out, whole.
---
--- ROOT CAUSE ENCODED:
--- The bounds counted bytes and cut there, so a path such as /Users/Zoé/… could
--- end in half a letter, which is not valid UTF-8 and cannot be displayed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Diagnosis = require("ai.engine.local_servers.mlx_bootstrap_diagnosis")

--- Repeats "é" after some ASCII, so that a byte limit falls on either half.
local function accented(offset) return ("x"):rep(offset) .. ("é"):rep(600) end

helpers.describe("installer text limits on accented text", function()
	helpers.it("bounds a kept line at a whole letter", function()
		for offset = 0, 1 do
			local tail = Diagnosis.new_tail()
			tail.push(accented(offset) .. "\n")
			local line = tail.lines()[1]
			helpers.assert_not_nil(utf8.len(line), "half a letter with offset " .. offset)
			helpers.assert_eq(line:sub(-3), "…")
			helpers.assert_true(#line < #accented(offset), "the line stays bounded")
		end
	end)

	helpers.it("bounds the detail the user reads at a whole letter", function()
		for offset = 0, 1 do
			local cause = Diagnosis.classify({ accented(offset) }, 1, {})
			for _, text in ipairs({ Diagnosis.summary(cause), cause.line }) do
				helpers.assert_not_nil(utf8.len(text), "half a letter with offset " .. offset)
			end
		end
	end)
end)
