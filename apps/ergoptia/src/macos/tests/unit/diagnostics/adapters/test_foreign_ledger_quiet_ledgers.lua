--- tests/unit/diagnostics/adapters/test_foreign_ledger_quiet_ledgers.lua

--- ==============================================================================
--- MODULE: Foreign Ledger Quiet And Finished Readers (macOS)
--- DESCRIPTION:
--- A ledger with nothing to apply is ready without being read further, a
--- finished reader keeps no bytes and a doubled quote hides no closing quote.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.diagnostics.foreign_ledger_reader")

local QUIET = { "ready", { chunk = "", uncommitted = true } }

helpers.describe("foreign ledger snapshot: nothing to apply", function()
	helpers.it("answers an empty ledger without reading past its end", function()
		helpers.assert_eq({ Ledger.verify("") }, QUIET)
	end)

	helpers.it("answers the same when a finished quiet reader is advanced again", function()
		Ledger.with("BEGIN;\n", function(adapter)
			local reader = adapter.open("/ledger", 7, 0)
			helpers.assert_eq({ adapter.advance(reader) }, QUIET)
			helpers.assert_eq({ adapter.advance(reader) }, QUIET)
		end)
	end)

	helpers.it("answers a ledger that lost the commit behind a stored offset", function()
		Ledger.with("ab", function(adapter, _, digest)
			local context = digest.new("SHA256")
			context:append("ab")
			context:finish()
			helpers.assert_eq({ adapter.advance(adapter.open("/ledger", 2, 2, context:value())) }, QUIET)
		end)
	end)
end)

helpers.describe("foreign ledger snapshot: quotes and finished readers", function()
	helpers.it("closes a string whose last character is an escaped quote", function()
		local source = "'a'''\nCOMMIT;\n"
		local _, receipt = Ledger.verify(source)
		helpers.assert_eq(receipt.applied_to, #source)
	end)

	helpers.it("keeps no collected bytes once the chunk is handed over", function()
		Ledger.with("a\nCOMMIT;\n", function(adapter)
			local reader = adapter.open("/ledger", 10, 0)
			local status, receipt = adapter.advance(reader)
			helpers.assert_eq({ status, receipt.chunk }, { "ready", "a\nCOMMIT;\n" })
			helpers.assert_eq(reader.chunks, {})
		end)
	end)
end)
