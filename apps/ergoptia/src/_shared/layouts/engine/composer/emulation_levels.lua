--- _shared/layouts/engine/composer/emulation_levels.lua

--- ==============================================================================
--- MODULE: Emulation Levels (Shared)
--- DESCRIPTION:
--- What the layout emulation types on every key from the neutral state, level by
--- level, for the keyboard map window. It follows the rules typing follows
--- (keylayout_emulation.lua): the row switches, the number-row order, AltGr left
--- to the OS layout while its switch is off. Pure Lua; it reads a session
--- without changing its dead-key state.
--- ==============================================================================

local Emulation = require("layouts.engine.composer.keylayout_emulation")

local M = {}

local LEVELS = {
	{ name = "base", shift = false, option = false },
	{ name = "shift", shift = true, option = false },
	{ name = "altgr", shift = false, option = true },
	{ name = "shift_altgr", shift = true, option = true },
}

--- What a resolved key shows: its text, a dead key's accent, nil for nothing.
local function cell(found)
	if found.kind == "text" then return found.text end
	return found.kind == "dead" and { dead = found.text } or nil
end

--- What one level types, key by key.
local function cells(session, level)
	local model, swaps = session.model, session.config.swaps[false]
	local found = {}
	for code, mac in pairs(model.mac_codes) do
		if Emulation.row_emulated(session, code) then
			-- A number row in the other order types its digits without Shift.
			local shift = level.shift
			if not level.option and swaps[code] == true then shift = not shift end
			found[code] = cell(Emulation.resolve(model, model.levels[Emulation.combo_key(shift, false, level.option)], mac))
		end
	end
	return found
end

--- Every level the emulation types.
--- @param session table A configured session of keylayout_emulation.
--- @return table levels { base, shift, altgr, shift_altgr }, each
---   { code = text, or { dead = its accent } }; no AltGr level while the
---   emulation leaves AltGr to the OS layout.
function M.of(session)
	local config = session.config
	if config == nil then error("The emulation session is not configured.") end
	local levels = {}
	for _, level in ipairs(LEVELS) do
		if config.base and (not level.option or config.alt_gr) then levels[level.name] = cells(session, level) end
	end
	return levels
end

return M
