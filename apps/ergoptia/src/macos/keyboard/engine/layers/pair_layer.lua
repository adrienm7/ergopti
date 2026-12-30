--- keyboard/engine/layers/pair_layer.lua

--- ==============================================================================
--- MODULE: Karabiner Pair Layer Holds
--- DESCRIPTION:
--- What a pair whose hold is the navigation layer does to a layer its first key
--- already holds. The layer belongs to every key that holds it, as in the
--- Windows and Linux engines: the second key's release must not end it under
--- the first.
--- ==============================================================================

local M = {}

--- The events a pair's hold sends at its release.
--- @param hold_action table Hold action definition.
--- @param layer_is_shared boolean Whether the hold is the layer the first key holds.
--- @param once_first_is_up function Gates one event on the first key being up.
--- @return table|nil events
function M.hold_release_events(hold_action, layer_is_shared, once_first_is_up)
	local after = hold_action.karabiner_to_after_key_up
	if not after or not layer_is_shared then return after end
	local events = {}
	for index, event in ipairs(after) do events[index] = once_first_is_up(event) end
	return events
end

return M
