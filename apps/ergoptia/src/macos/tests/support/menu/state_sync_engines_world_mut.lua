--- tests/support/menu/state_sync_engines_world_mut.lua

--- ==============================================================================
--- MODULE: State Sync Engines World
--- DESCRIPTION:
--- What both engine sync suites expect and set up.
--- ==============================================================================

--- Gives the sync a shortcuts owner whose layer is off.
local function with_shortcuts(f, names, fields)
	local owner = f.owner("shortcuts", names, fields)
	owner.pause_bindings = owner.pause_bindings or function() return true end
	f.deps.core_mods.shortcuts_mod = owner
	return owner
end

return {
	with_shortcuts = with_shortcuts,
}
