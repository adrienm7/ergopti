--- tests/support/keystats/journal_batch_stub.lua

--- ==============================================================================
--- MODULE: Journal Batch Stub
--- DESCRIPTION:
--- Gives a per-row today.log stub (append_log) the batch surface the deferred
--- drain writes through: append_batch, pending_entries and has_pending_entry.
--- A refused row keeps the batch pending with its accepted prefix, as the real
--- journal keeps a refused write's verified prefix, so a retry of the exact
--- batch never records a row twice.
--- ==============================================================================

local M = {}

--- Adds the batch surface to a stub that only knows append_log.
--- @param stub table Rotation stub with append_log(entry).
--- @return table stub The same table.
function M.complete(stub)
	assert(type(stub) == "table" and type(stub.append_log) == "function", "a per-row journal stub is required")
	local pending, accepted = nil, 0
	stub.append_batch = function(entries)
		if pending ~= nil then
			if #entries ~= #pending then return false end
			for index, entry in ipairs(entries) do
				if pending[index] ~= entry then return false end
			end
		else
			pending, accepted = entries, 0
		end
		while accepted < #pending do
			local ok, result = pcall(stub.append_log, pending[accepted + 1])
			if not ok then error(result, 0) end
			if result ~= true then return false end
			accepted = accepted + 1
		end
		pending, accepted = nil, 0
		return true
	end
	stub.pending_entries = function()
		if pending == nil then return nil end
		local copy = {}
		for index, entry in ipairs(pending) do copy[index] = entry end
		return copy
	end
	stub.has_pending_entry = stub.has_pending_entry or function(entry)
		for _, owned in ipairs(pending or {}) do
			if owned == entry then return true end
		end
		return false
	end
	return stub
end

return M
