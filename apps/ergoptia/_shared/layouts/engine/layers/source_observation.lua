--- _shared/layouts/engine/layers/source_observation.lua

--- ==============================================================================
--- MODULE: Layer Source Observation
--- DESCRIPTION:
--- The bookkeeping both Lua drivers' navigation layer loads use to tell
--- whether a load observed its sources through the genuine ports: a tracker
--- that withdraws eligibility as soon as a port is replaced around any call,
--- and the check that the files a load read still hold the same bytes.
---
--- FEATURES & RATIONALE:
--- 1. One copy on both Lua drivers: the macOS and Linux navigation layers each
---    spelled the same rejoin, invoke and current closures.
--- 2. Eligibility is checked before and after every port call, so a port
---    replaced during a call cannot vouch for the result it returned.
--- 3. Pure: the driver passes its port check, its reader and its sealed check.
--- ==============================================================================

local M = {}

--- A tracker of one load's eligibility.
--- @param ports_current function ports_current() -> boolean, the genuine ports are in place.
--- @return table tracker { eligible, rejoin(), invoke(port, ...) }
function M.tracker(ports_current)
	local tracker = { eligible = ports_current() }
	function tracker.rejoin()
		if not ports_current() then tracker.eligible = false end
	end
	function tracker.invoke(port, ...)
		tracker.rejoin()
		local result = port(...)
		tracker.rejoin()
		return result
	end
	return tracker
end

--- Whether every source a load read still reads the same, inside a sealed record.
--- @param sources table Array of { path, status, [field] } the load remembered.
--- @param read function read(path) -> content, status
--- @param sealed function sealed() -> boolean
--- @param field string The source field holding the content read.
--- @return boolean current
function M.sources_current(sources, read, sealed, field)
	if not sealed() then return false end
	for _, source in ipairs(sources) do
		local content, status = read(source.path)
		if content ~= source[field] or status ~= source.status or not sealed() then return false end
	end
	return sealed()
end

return M
