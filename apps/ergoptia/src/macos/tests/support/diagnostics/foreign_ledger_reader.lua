--- tests/support/diagnostics/foreign_ledger_reader.lua

--- ==============================================================================
--- MODULE: Foreign Ledger Reader Fixture (macOS)
--- DESCRIPTION:
--- Verifies an in-memory ledger through the real snapshot reader.
--- ==============================================================================

local helpers = require("tests.helpers")
local ContentDigest = require("tests.support.content_digest")

local M = {}

--- Runs body(adapter, world, digest) over an in-memory ledger holding `bytes`.
--- world.reads records each read's size; world.no_hash refuses a new digest;
--- world.changed_bytes replaces the ledger before its second pass.
--- @param bytes string The whole ledger.
--- @param body function
function M.with(bytes, body)
	local digest = ContentDigest.create()
	local world = { reads = {} }
	helpers.with_stub_scope({ "diagnostics.adapters.foreign_ledger_snapshot" }, function()
		_G.hs = { hash = { new = function(algorithm)
			if world.no_hash then return nil end
			return digest.new(algorithm)
		end } }
		local adapter = require("diagnostics.adapters.foreign_ledger_snapshot")
		local original = io.open
		io.open = function(path, mode)
			if path ~= "/ledger" then return original(path, mode) end
			local position, seeks = 0, 0
			return {
				seek = function(_, _, offset)
					position, seeks = offset, seeks + 1
					-- The first seek opens the ledger, the second starts its second pass.
					if seeks == 2 and world.changed_bytes then bytes = world.changed_bytes end
					return offset
				end,
				read = function(_, count)
					-- Like a real stream, the end of the file answers nil, even to read(0).
					if position >= #bytes then return nil end
					local result = bytes:sub(position + 1, position + count)
					position = position + #result
					world.reads[#world.reads + 1] = #result
					return result
				end,
				close = function() return true end,
			}
		end
		local ok, err = xpcall(function() body(adapter, world, digest) end, debug.traceback)
		io.open = original
		if not ok then error(err, 0) end
	end)
end

--- Verifies `bytes` in one pass.
--- @param bytes string The whole ledger.
--- @return string status
--- @return table|string|nil receipt
function M.verify(bytes)
	local status, receipt
	M.with(bytes, function(adapter)
		status, receipt = adapter.advance(adapter.open("/ledger", #bytes, 0))
	end)
	return status, receipt
end

return M
