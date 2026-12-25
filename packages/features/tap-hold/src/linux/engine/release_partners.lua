--- tap_hold/engine/release_partners.lua

--- ==============================================================================
--- MODULE: Release Partners (Linux)
--- DESCRIPTION:
--- The keys whose release together runs a shortcut (left Ctrl and left Shift): a
--- key pressed under its partner runs no tap, or one gesture would act twice.
---
--- FEATURES & RATIONALE:
--- 1. One table for the daemon's life, filled in place: every engine built after a
---    tap-hold reload keeps reading it.
--- 2. The Shortcuts switch is asked at each such tap, so turning it off gives the
---    two keys their taps back at once.
--- ==============================================================================

local M = {}

--- Key code -> the codes of the keys it is released with.
M.by_code = {}

local _shortcuts_on = function() return false end

--- Whether the shortcuts of these pairs run now.
--- @return boolean
function M.live() return _shortcuts_on() == true end

--- Names the pairs.
--- @param key_codes table Key id -> code.
--- @param pairs_bound table Array of { key id, key id }.
--- @param shortcuts_on function () -> boolean, the Shortcuts switch.
function M.set(key_codes, pairs_bound, shortcuts_on)
	assert(type(shortcuts_on) == "function", "release partners need the Shortcuts switch")
	_shortcuts_on = shortcuts_on
	for code in pairs(M.by_code) do M.by_code[code] = nil end
	for _, pair in ipairs(pairs_bound) do
		for index, key_id in ipairs(pair) do
			local code, partner = key_codes[key_id], key_codes[pair[3 - index]]
			if code and partner then
				M.by_code[code] = M.by_code[code] or {}
				table.insert(M.by_code[code], partner)
			end
		end
	end
end

return M
