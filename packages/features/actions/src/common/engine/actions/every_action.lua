--- _shared/shortcuts/engine/actions/every_action.lua

--- ==============================================================================
--- MODULE: Every Action Of The Picker
--- DESCRIPTION:
--- Completes the actions a Lua driver offers with the ones it leaves to the
--- other systems, greyed with their reason, each where the shared order has it.
--- ==============================================================================

local M = {}

local Refused = require("shortcuts.engine.actions.refused_actions")

--- Greys the actions that need a value, for a window with no place to ask for it.
--- @param items table The picker's items, changed in place.
--- @param needs_value function (id) -> anything but nil when the action takes one.
--- @param translate function (locale key) -> text.
function M.grey_valued(items, needs_value, translate)
	for _, item in ipairs(items) do
		if item.type == "action" and needs_value(item.id) then
			item.parameter, item.parameterValue = nil, nil
			item.disabled, item.hint = true, translate("shortcut_sequences.editor.needs_value")
		end
	end
end

--- The greyed row of an action a driver cannot run.
--- @return table item
local function refused_item(refused, translate)
	return { type = "action", id = refused.id, label = translate("sg_actions." .. refused.id), disabled = true,
		hint = translate(refused.reason_key) }
end

--- Adds the refused actions to items that have no order of their own.
--- @param items table Added to in place.
--- @param driver string "hs" or "linux".
--- @param translate function (locale key) -> text.
function M.append_refused(items, driver, translate)
	local listed = {}
	for _, item in ipairs(items) do listed[item.id] = true end
	for _, refused in ipairs(Refused[driver]) do
		if not listed[refused.id] then items[#items + 1] = refused_item(refused, translate) end
	end
end

--- Puts the refused actions in a picker's items, each at its place.
--- @param items table Array of { type = "heading"|"action", id, label, … }.
--- @param driver string "hs" or "linux".
--- @param translate function (locale key) -> text.
--- @param replace function|nil (id) -> an item to list in its place, false for
---   none (the action is on offer under another name), nil for the greyed row.
--- @return table items A new array.
function M.complete(items, driver, translate, replace)
	local before, after = {}, {}
	for _, refused in ipairs(Refused[driver]) do
		local places, anchor = refused.after and after or before, refused.after or refused.before
		places[anchor] = places[anchor] or {}
		table.insert(places[anchor], refused)
	end
	local complete = {}
	local function add_refused(refused)
		local item = replace and replace(refused.id)
		if item == nil then item = refused_item(refused, translate) end
		if item then complete[#complete + 1] = item end
		for _, follower in ipairs(after[refused.id] or {}) do add_refused(follower) end
	end
	for _, item in ipairs(items) do
		for _, refused in ipairs(before[item.id] or {}) do add_refused(refused) end
		complete[#complete + 1] = item
		for _, refused in ipairs(after[item.id] or {}) do add_refused(refused) end
	end
	return complete
end

return M
