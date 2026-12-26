--- tests/unit/diagnostics/adapters/test_foreign_ledger_changing_source.lua

--- ==============================================================================
--- MODULE: Foreign Ledger That Changes While Read (macOS)
--- DESCRIPTION:
--- A ledger rewritten between the two passes is refused as a framing failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local ContentDigest = require("tests.support.content_digest")

helpers.describe("foreign ledger: rewritten between its passes", function()
	helpers.it("names the framing when the second pass ends elsewhere", function()
		local first = "BEGIN;\nx\nCOMMIT;\n"
		local second = string.rep("y", #first)
		local digest = ContentDigest.create()
		local module = "diagnostics.adapters.foreign_ledger_snapshot"
		helpers.with_stub_scope({ module }, function()
			_G.hs = { hash = { new = function(algorithm) return digest.new(algorithm) end } }
			local bytes, position, rewinds = first, 0, 0
			local original = io.open
			io.open = function(path, mode)
				if path ~= "/ledger" then return original(path, mode) end
				return {
					seek = function(_, _, offset)
						position, rewinds = offset, rewinds + 1
						if rewinds > 1 then bytes = second end
						return offset
					end,
					read = function(_, count)
						local result = bytes:sub(position + 1, position + count)
						position = position + #result
						return result
					end,
					close = function() return true end,
				}
			end
			local ok, err = pcall(function()
				local adapter = require(module)
				local status, receipt = adapter.advance(adapter.open("/ledger", #first, 0))
				helpers.assert_eq({ status, receipt }, { "failed", "framing" })
			end)
			io.open = original
			if not ok then error(err, 0) end
		end)
	end)
end)
