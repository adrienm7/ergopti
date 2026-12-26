--- tests/unit/diagnostics/adapters/test_foreign_ledger_receipts.lua

--- ==============================================================================
--- MODULE: Foreign Ledger Receipts And Consecutive Batches (macOS)
--- DESCRIPTION:
--- Every COMMIT line counts, a comment that ends in a quote opens no string, a
--- hash that answers no SHA-256 is refused and a closed reader holds no bytes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.diagnostics.foreign_ledger_reader")

local BATCH = "a\nCOMMIT;\n"

helpers.describe("foreign ledger snapshot: every committed line", function()
	helpers.it("commits through the second of two COMMIT lines", function()
		local source = BATCH .. "COMMIT;\n"
		local _, receipt = Ledger.verify(source)
		helpers.assert_eq(receipt.applied_to, #source)
	end)

	helpers.it("opens no string at a quote that ends a comment", function()
		local source = "-- don'\nCOMMIT;\n"
		local _, receipt = Ledger.verify(source)
		helpers.assert_eq(receipt.applied_to, #source)
	end)
end)

helpers.describe("foreign ledger snapshot: what it holds and accepts", function()
	helpers.it("drops the collected bytes when it is closed midway", function()
		local source = BATCH:rep(3)
		Ledger.with(source, function(adapter)
			local reader = adapter.open("/ledger", #source, 0)
			adapter.BYTES_PER_TURN = #source + 4
			helpers.assert_eq(adapter.advance(reader), "pending")
			helpers.assert_true(#reader.chunks > 0, "the second pass had started collecting")
			adapter.close(reader)
			helpers.assert_eq(reader.chunks, {})
		end)
	end)

	helpers.it("refuses a digest that is not sixty four hexadecimal digits", function()
		for _, value in ipairs({ ("z"):rep(64), ("a"):rep(63), ("a"):rep(65), 64 }) do
			Ledger.with(BATCH, function(adapter)
				hs.hash.new = function()
					local context = {}
					function context:append() return self end
					function context:finish() return self end
					function context:value() return value end
					return context
				end
				local status, stage = adapter.advance(adapter.open("/ledger", #BATCH, 0))
				helpers.assert_eq({ status, stage }, { "failed", "hash" }, tostring(value))
			end)
		end
	end)
end)
