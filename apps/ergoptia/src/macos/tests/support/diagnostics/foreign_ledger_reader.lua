--- tests/support/diagnostics/foreign_ledger_reader.lua

--- ==============================================================================
--- MODULE: Foreign Ledger Reader Fixture (macOS)
--- DESCRIPTION:
--- Verifies an in-memory ledger through the real snapshot reader.
--- ==============================================================================

local helpers = require("tests.helpers")
local ContentDigest = require("tests.support.content_digest")

local M = {}

--- Verifies `bytes` in one pass.
--- @param bytes string The whole ledger.
--- @return string status
--- @return table|string|nil receipt
function M.verify(bytes)
	local status, receipt
	local digest = ContentDigest.create()
	helpers.with_stub_scope({ "diagnostics.adapters.foreign_ledger_snapshot" }, function()
		_G.hs = { hash = { new = digest.new } }
		local adapter = require("diagnostics.adapters.foreign_ledger_snapshot")
		local original = io.open
		io.open = function(path, mode)
			if path ~= "/ledger" then return original(path, mode) end
			local position = 0
			return {
				seek = function(_, _, offset) position = offset; return offset end,
				read = function(_, count)
					local result = bytes:sub(position + 1, position + count)
					position = position + #result
					return result
				end,
				close = function() return true end,
			}
		end
		local ok, err = xpcall(function()
			status, receipt = adapter.advance(adapter.open("/ledger", #bytes, 0))
		end, debug.traceback)
		io.open = original
		if not ok then error(err, 0) end
	end)
	return status, receipt
end

return M
