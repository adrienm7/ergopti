--- _shared/shortcuts/engine/physical_availability.lua

--- ==============================================================================
--- MODULE: Physical Shortcut Admission
--- DESCRIPTION:
--- Separates GUI readiness from native source, all-owner collision and output
--- capability. Disabled mappings and removal retain their established publisher.
--- ==============================================================================

local M = {}

--- Accepts only a strict native capability acknowledgement.
--- @param query function Native capability getter; no GUI or configuration work.
--- @return boolean ready False also covers missing, unknown and throwing ports.
function M.ready(query)
	if type(query) ~= "function" then return false end
	local called, available = pcall(query)
	return called and available == true
end

--- Captures immutable scalar rows before native admission callbacks can change them.
--- Existing publishers remain responsible for field/domain and duplicate validation.
--- @param rows table Caller-owned dense update array.
--- @return table|nil captured Detached plain scalar rows, or a malformed refusal.
function M.capture_updates(rows)
	if type(rows) ~= "table" or getmetatable(rows) ~= nil or #rows == 0 then return nil end
	local captured, count = {}, 0
	for index, row in pairs(rows) do
		if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #rows
			or type(row) ~= "table" or getmetatable(row) ~= nil then return nil end
		local copy = {}
		for key, value in pairs(row) do
			local kind = type(value)
			if type(key) ~= "string" or kind ~= "string" and kind ~= "boolean" and kind ~= "number" then return nil end
			copy[key] = value
		end
		captured[index], count = copy, count + 1
	end
	if count ~= #rows then return nil end
	return captured
end

return M
