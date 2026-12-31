--- common/layouts/engine/emulation/recents.lua

--- ==============================================================================
--- MODULE: Recently Emulated Layouts (Shared)
--- DESCRIPTION:
--- The layouts chosen last for the emulation (layout.emulated_layout_recents),
--- most recent first, and the quick choices the « Layout to emulate » menu
--- draws from them above « Others… » (maintainer decision of 2026-11-25).
--- macOS and Linux run this module; Windows runs its twin in
--- layouts/engine/keylayout/emulation_recents.ahk, and both replay
--- common/tests/corpus/layouts/emulation_recents_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. One length: emulation.recent_count of common/layouts/data/defaults.json,
---    generated into emulation_defaults.lua, never a literal in a driver.
--- 2. « None » is never recorded: it is always the first row of the menu, so a
---    recent slot spent on it would hide a layout.
--- 3. The menu always shows the layout in force: it leads the quick choices
---    even when another owner (the onboarding, a hand edit) chose it, so the
---    radio group keeps exactly one checked row.
--- ==============================================================================

local M = {}

local Defaults = require("layouts.engine.emulation.emulation_defaults")

local ID_PATTERN = "^[a-z][a-z0-9_]*$"

--- How many recent layouts the menu offers.
--- @return number count A whole number of at least one.
function M.count()
	return Defaults.recent_count
end

--- Whether a value is spelled as a layout id (« None » is, too).
--- @param value any
--- @return boolean
function M.is_id(value) return type(value) == "string" and value:match(ID_PATTERN) ~= nil end

--- Validates a stored list: distinct layout ids, « None » excluded.
--- @param value any The stored value.
--- @return boolean valid
--- @return string|nil detail Why it is refused.
function M.valid(value)
	if type(value) ~= "table" then return false, "the value is not a list" end
	local seen = {}
	for index = 1, #value do
		local id = value[index]
		if not M.is_id(id) or id == "none" then
			return false, "the list holds something other than a layout id"
		end
		if seen[id] then return false, "the list names a layout twice" end
		seen[id] = true
	end
	for key in pairs(value) do
		if type(key) ~= "number" or key ~= math.floor(key) or key < 1 or key > #value then
			return false, "the value is not a list"
		end
	end
	return true
end

--- The list after a choice: the chosen layout first, then the others in order.
--- @param recents table The stored list (M.valid).
--- @param choice string "none", a built-in variant or a registry id.
--- @param count number|nil The length; M.count() when omitted.
--- @return table recents A new list; « None » leaves the order unchanged.
function M.after(recents, choice, count)
	count = count or M.count()
	local result = {}
	if choice ~= "none" then result[1] = choice end
	for _, id in ipairs(recents) do
		if #result >= count then break end
		if id ~= choice then result[#result + 1] = id end
	end
	return result
end

--- The list once a layout replaces the one in force. The one left is recorded
--- too when another owner (the onboarding, a hand edit) chose it: nothing else
--- would offer it again.
--- @param recents table The stored list (M.valid).
--- @param current string The choice in force ("none" when nothing is emulated).
--- @param choice string The choice that replaces it.
--- @param count number|nil The length; M.count() when omitted.
--- @return table recents A new list.
function M.replacing(recents, current, choice, count)
	local known = false
	for _, id in ipairs(recents) do known = known or id == current end
	return M.after(known and recents or M.after(recents, current, count), choice, count)
end

--- The quick choices under « None »: the layout in force first, then the
--- recent ones the catalogue still offers, at most count of them.
--- @param current string The choice in force ("none" when nothing is emulated).
--- @param recents table The stored list (M.valid).
--- @param offered function (id) -> whether the catalogue offers the layout.
--- @param count number|nil The length; M.count() when omitted.
--- @return table ids
function M.quick(current, recents, offered, count)
	count = count or M.count()
	local ids, seen = {}, {}
	if current ~= "none" then
		ids[1], seen[current] = current, true
	end
	for _, id in ipairs(recents) do
		if #ids >= count then break end
		if not seen[id] and offered(id) then
			ids[#ids + 1], seen[id] = id, true
		end
	end
	return ids
end

return M
