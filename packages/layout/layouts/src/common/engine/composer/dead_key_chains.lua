--- _shared/layouts/engine/composer/dead_key_chains.lua

--- ==============================================================================
--- MODULE: Dead-Key Chains
--- DESCRIPTION:
--- Says how long the Compose sequences of a layout may grow. A dead key pressed
--- inside a dead key enters another state; in most layouts that ends, but in
--- one whose dead keys loop it never does. Pure: xkb_converter.lua gives the
--- actions, and its Python twin holds the same rule (keylayout_to_xkb.py).
--- ==============================================================================

local M = {}

-- The dead keys a sequence may chain in a layout whose dead keys loop; bépo, the
-- longest chains of the registry, has no loop and keeps all of its own.
local LOOPING_CHAIN_KEYS = 2

--- Dead-key state -> the states a key enters from it typing nothing.
--- @param ids table Sorted action ids.
--- @param actions table Action id -> { list = { { state, next, output }... } }.
--- @param typed function (action id) -> whether a key sends the action.
--- @param is_printable function (text) -> whether it types something visible.
--- @return table chains
local function silent_chains(ids, actions, typed, is_printable)
	local chains = {}
	for _, action_id in ipairs(ids) do
		if typed(action_id) then
			for _, when in ipairs(actions[action_id].list) do
				if when.state ~= "none" and (when.next or "") ~= "" and not is_printable(when.output or "") then
					chains[when.state] = chains[when.state] or {}
					table.insert(chains[when.state], when.next)
				end
			end
		end
	end
	return chains
end

--- How many keys a sequence entering each state may hold, nil for any. A layout
--- whose dead keys lead back to one another (Optimot: acute, grave, acute...)
--- has endless sequences. Every sequence of LOOPING_CHAIN_KEYS keys is then
--- kept, and the shortest ones of a state none of those enters.
--- @param direct table Sorted states a key enters from rest.
--- @param ids table Sorted action ids.
--- @param actions table Action id -> { list = { { state, next, output }... } }.
--- @param typed function (action id) -> whether a key sends the action.
--- @param is_printable function (text) -> whether it types something visible.
--- @return table|nil longest State -> its most keys, nil when no dead key loops.
function M.longest_sequences(direct, ids, actions, typed, is_printable)
	local chains = silent_chains(ids, actions, typed, is_printable)
	local shortest, reached, waiting = {}, {}, {}
	for _, state in ipairs(direct) do
		shortest[state] = 1
		reached[#reached + 1] = state
	end
	local at = 1
	while reached[at] ~= nil do
		local state = reached[at]
		for _, entered in ipairs(chains[state] or {}) do
			waiting[entered] = (waiting[entered] or 0) + 1
			if shortest[entered] == nil then
				shortest[entered] = shortest[state] + 1
				reached[#reached + 1] = entered
			end
		end
		at = at + 1
	end
	-- What is left once the states nothing left enters are removed is a loop.
	local free = {}
	for _, state in ipairs(reached) do
		if waiting[state] == nil then free[#free + 1] = state end
	end
	at = 1
	while free[at] ~= nil do
		for _, entered in ipairs(chains[free[at]] or {}) do
			waiting[entered] = waiting[entered] - 1
			if waiting[entered] == 0 then free[#free + 1] = entered end
		end
		at = at + 1
	end
	if #free == #reached then return nil end
	local longest = {}
	for state, keys in pairs(shortest) do longest[state] = math.max(LOOPING_CHAIN_KEYS, keys) end
	return longest
end

return M
