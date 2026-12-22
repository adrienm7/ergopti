--- _shared/metrics/engine/privacy/hotstring_family.lua

--- ==============================================================================
--- MODULE: Hotstring Family
--- DESCRIPTION:
--- The family a hotstring group is stored and ranked as. The keystats keep it in
--- clear (events_hotstring.h_type), so it must never carry a name the user
--- chose: a group no shipped family lists is stored as the user's own, and an
--- extension pack's as an extension.
---
--- FEATURES & RATIONALE:
--- 1. One rule for writing and reading: rows written before it, which hold a
---    raw group, read as the family they would be stored as today.
--- 2. An allowlist, so a kind of group added later cannot leak its name.
--- 3. The drivers spell one group with or without underscores and in any case;
---    both spellings are one family.
--- Windows runs its twin, windows/metrics/engine/privacy/hotstring_family.ahk; both
--- replay _shared/tests/corpus/metrics/hotstring_usage_vectors.json.
--- ==============================================================================

local Data = require("metrics.engine.privacy.hotstring_family_data")

local M = {}

--- The family of a hotstring whose group was not recorded.
M.UNCLASSIFIED = Data.unclassified

--- Returns the family of one hotstring group.
--- @param group string|nil The group as the driver names it, or a stored family.
--- @return string family
function M.of(group)
	if type(group) ~= "string" or group == "" then return Data.unclassified end
	local lower = group:lower()
	for _, prefix in ipairs(Data.extension_prefixes) do
		if lower:sub(1, #prefix) == prefix then return Data.extensions end
	end
	return Data.groups[(lower:gsub("_", ""))] or Data.personal
end

return M
