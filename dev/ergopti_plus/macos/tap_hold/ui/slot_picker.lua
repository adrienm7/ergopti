--- tap_hold/ui/slot_picker.lua

--- ==============================================================================
--- MODULE: Tap-Hold Slot Picker (macOS)
--- DESCRIPTION:
--- The shared action picker for one slot of the remap engine: a key's tap or
--- hold, or one of a key pair's three slots, with the actions that slot can run.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "menu.tap_holds.picker"

-- The id of the remap catalogue's "no action" entry. The shared picker draws
-- its own row for it, so the catalogue's entry is not listed twice.
M.NONE_ACTION_ID = require("tap_hold.engine.tap_dance_fields").NONE

--- Whether one catalogue action may fill a slot.
---   "tap"   — excludes actions with tappable == false (modifiers, combos, layer-hold).
---   "hold"  — only actions with holdable == true (modifiers, combos, layer-hold).
---   "combo" — every action but those no chord runs on any OS (the one-shot
---             Shift, maintainer decision of 2026-11-06), as Windows and Linux.
--- @param action table Catalogue entry.
--- @param slot string "tap", "hold" or "combo".
--- @return boolean
local function slot_accepts(action, slot)
	if slot == "hold" then return action.holdable == true end
	if slot == "tap" then return action.tappable ~= false end
	return require("tap_hold.engine.key_combinations").CHORD_REFUSED_EVERYWHERE[action.id] ~= true
end

--- Builds the shared picker's items for one slot: the remap catalogue in its
--- order, one heading per category, and the set of ids the slot accepts.
--- @param karabiner table Remap facade.
--- @param slot string "tap", "hold" or "combo".
--- @return table items, table admitted id → true, "none" included.
local function slot_picker_items(karabiner, slot)
	local items, admitted = {}, { [M.NONE_ACTION_ID] = true }
	local category = nil
	for _, action in ipairs(karabiner.AVAILABLE_ACTIONS or {}) do
		if action.id ~= M.NONE_ACTION_ID and slot_accepts(action, slot) then
			if action.category ~= category then
				category = action.category
				if type(category) == "string" and category ~= "" then
					items[#items + 1] = { type = "heading", level = 1, text = category }
				end
			end
			items[#items + 1] = { type = "action", id = action.id, label = action.label }
			admitted[action.id] = true
		end
	end
	return items, admitted
end

--- Opens the shared action picker, the window gestures and keyboard shortcuts
--- use, for one remap slot: a key's tap or hold, or one of a key pair's three
--- slots. A pick goes through the slot's own setter, then the exact
--- regeneration and the menu refresh; an id the slot does not offer, or a
--- refused setter, keeps the picker open.
--- @param karabiner table Remap facade.
--- @param target table { slot = "tap"|"hold"|"combo", id = remap key or pair id,
---   presentation_id, suffix = translated title suffix, getter, setter = facade
---   method names, field = the tap-dance slot both take after the id, or nil }.
--- @param commit function(mutate) Saves and deploys one change; returns whether it did.
--- @return boolean opened
function M.open(karabiner, target, commit)
	local read_ok, current = pcall(karabiner[target.getter], target.id, target.field)
	if not read_ok or type(current) ~= "string" then current = M.NONE_ACTION_ID end
	local items, admitted = slot_picker_items(karabiner, target.slot)
	Logger.debug(LOG, "Opening the %s action picker for '%s' (current='%s').",
		target.setter, target.id, current)
	local opened = require("shortcuts.ui.action_picker").open({
		presentation_id     = target.presentation_id,
		presentation_suffix = target.suffix,
		current             = current,
		items               = items,
	}, function(action_id)
		if type(action_id) ~= "string" or not admitted[action_id] then
			Logger.error(LOG, "The %s slot of '%s' does not offer the picked action '%s'.",
				target.slot, target.id, tostring(action_id))
			return false
		end
		return commit(function()
			if target.field then return karabiner[target.setter](target.id, target.field, action_id) end
			return karabiner[target.setter](target.id, action_id)
		end)
	end)
	if opened ~= true then
		Logger.error(LOG, "The %s action picker of '%s' did not open.", target.setter, target.id)
		return false
	end
	return true
end

--- Every action a key of a keyboard set apart may run: the shared catalogue, where
--- the ones the remap engine has keys for are its own and the rest are relayed
--- (keyboard/engine/runtime/relayed_actions.lua), then what only that engine has.
--- @param karabiner table Remap facade.
--- @return table items, table admitted id → true.
local function every_tap(karabiner)
	local I18n = require("core.i18n.engine.i18n")
	local names = require("tap_hold.engine.file").context()
	local own, own_ids = slot_picker_items(karabiner, "tap")
	local EveryAction, gestures = require("shortcuts.engine.actions.every_action"), require("gestures.engine")
	local offered = require("layouts.ui.menu.keyboard_slots").build_action_items(gestures)
	-- Greys the actions whose requirement is absent (the AI switched off).
	require("shortcuts.ui.menu.utils").picker_parameter_fields(gestures, offered)
	EveryAction.grey_valued(offered, gestures.get_action_parameter_spec, I18n.get)
	local listed = {}
	for _, item in ipairs(offered) do if item.type == "action" then listed[item.id] = true end end
	local items = EveryAction.complete(offered, "hs", I18n.get, function(id)
		local here = names.hs_of_action[id] or id
		if listed[here] then return false end
		listed[id] = true
		if own_ids[here] then return { type = "action", id = here, label = I18n.get("sg_actions." .. id) } end
	end)
	local admitted, heading = { [M.NONE_ACTION_ID] = true }, nil
	for _, item in ipairs(own) do
		if item.type == "heading" then heading = item
		elseif not (listed[item.id] or listed[names.shared_of_action[item.id] or item.id]) then
			items[#items + 1], heading = heading, nil
			items[#items + 1] = item
		end
	end
	for _, item in ipairs(items) do
		if item.type == "action" and not item.disabled then admitted[item.id] = true end
	end
	return items, admitted
end

--- Opens the shared picker on every tap, for a key no slot of the facade names (a
--- keyboard set apart, tap_hold/ui/keyboards_editor.lua).
--- @param karabiner table Remap facade.
--- @param target table { suffix, current = the action id now, named = as the file has it }.
--- @param on_picked function (action_id) -> boolean Whether the pick was saved.
--- @return boolean opened
function M.pick_tap(karabiner, target, on_picked)
	local items, admitted = every_tap(karabiner)
	return require("shortcuts.ui.action_picker").open({
		presentation_id = "tap_hold_action", presentation_suffix = target.suffix,
		current = admitted[target.named] and target.named or target.current, items = items,
	}, function(action_id)
		if type(action_id) ~= "string" or not admitted[action_id] then return false end
		return on_picked(action_id)
	end) == true
end

return M
