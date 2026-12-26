--- tests/unit/metrics/engine/journal/test_journal_timestamp.lua

--- ==============================================================================
--- MODULE: Journal Timestamp Limit Tests
--- DESCRIPTION:
--- The millisecond text at the top of a second, and what a refused clock reading
--- is reported as.
---
--- FEATURES & RATIONALE:
--- 1. A binary fraction just under one second tells truncation from overflow.
--- ==============================================================================

local helpers = require("tests.helpers")

local Timestamp = helpers.load_with_stubs("metrics.engine.journal.timestamp")

helpers.describe("journal timestamp limits", function()
	helpers.it("keeps three millisecond digits just before the next second", function()
		helpers.assert_eq(Timestamp.format_epoch(1700000000 + 1023 / 1024),
			os.date("%Y-%m-%d %H:%M:%S", 1700000000) .. ".999")
	end)

	helpers.it("says why a clock reading is refused", function()
		for _, call in ipairs({ Timestamp.format_epoch, Timestamp.day }) do
			local ok, failure = pcall(call, "1700000000")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("epoch must be a number", 1, true) ~= nil, tostring(failure))
		end
	end)
end)
