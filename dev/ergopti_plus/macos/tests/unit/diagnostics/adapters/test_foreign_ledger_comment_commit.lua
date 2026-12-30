--- tests/unit/diagnostics/adapters/test_foreign_ledger_comment_commit.lua

--- ==============================================================================
--- MODULE: Foreign Ledger COMMIT After A Comment (macOS)
--- DESCRIPTION:
--- A COMMIT line that follows a comment line commits the batch: the newline that
--- ends the comment is also the one that starts the COMMIT line.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.diagnostics.foreign_ledger_reader")

helpers.describe("foreign ledger snapshot: a comment before COMMIT", function()
	helpers.it("commits through the COMMIT line that follows a comment", function()
		local source = "a\n-- closing the batch\nCOMMIT;\n"
		local status, receipt = Ledger.verify(source)
		helpers.assert_eq(status, "ready")
		helpers.assert_eq(receipt.applied_to, #source)
		helpers.assert_eq(receipt.chunk, source)
	end)

	helpers.it("still ignores a COMMIT written inside the comment", function()
		local status, receipt = Ledger.verify("a\n-- COMMIT;\n")
		helpers.assert_eq(status, "ready")
		helpers.assert_eq(receipt, { chunk = "", uncommitted = true })
	end)
end)
