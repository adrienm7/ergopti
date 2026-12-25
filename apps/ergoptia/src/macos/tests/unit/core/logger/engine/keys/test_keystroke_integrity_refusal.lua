--- tests/unit/core/logger/engine/keys/test_keystroke_integrity_refusal.lua

--- ==============================================================================
--- MODULE: Keystroke Integrity Refusal
--- DESCRIPTION:
--- Proves that a decision outside the closed list is refused with its name.
---
--- WHY:
--- The refusal is raised inside a key tap: without the name, the crash line does
--- not say which tap sent a decision nobody counts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Integrity = require("core.logger.engine.keystroke_integrity")

helpers.describe("keystroke integrity: a decision nobody declared", function()
	helpers.it("is refused by its name", function()
		local ok, message = pcall(Integrity.record, "guessed")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(message, "infra.keystroke_integrity.record: unknown decision guessed")
	end)
end)

return true
