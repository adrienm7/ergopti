--- tests/unit/diagnostics/adapters/test_foreign_ledger_refused_close.lua

--- ==============================================================================
--- MODULE: Foreign Ledger Refusal Before Any Commit (macOS)
--- DESCRIPTION:
--- A ledger its head refuses is refused even without a committed transaction,
--- and a stream that will not close turns the refusal into a close failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.diagnostics.foreign_ledger_reader")

local SOURCE = "BEGIN;\n"

local function refusal() return "newer_ledger" end

helpers.describe("foreign ledger snapshot: refused head", function()
	helpers.it("refuses a ledger that holds no commit yet", function()
		Ledger.with(SOURCE, function(adapter)
			local reader = adapter.open("/ledger", #SOURCE, 0, nil, refusal)
			helpers.assert_eq({ adapter.advance(reader) }, { "refused", "newer_ledger" })
		end)
	end)

	helpers.it("fails on the close when the refused stream will not close", function()
		Ledger.with(SOURCE, function(adapter)
			local open = io.open
			io.open = function(path, mode)
				local handle = open(path, mode)
				if path == "/ledger" then handle.close = function() return false end end
				return handle
			end
			local reader = adapter.open("/ledger", #SOURCE, 0, nil, refusal)
			helpers.assert_eq({ adapter.advance(reader) }, { "failed", "close" })
		end)
	end)
end)
