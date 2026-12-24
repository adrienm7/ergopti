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

--- Opens the shared picker on the taps of the catalogue, for a key no slot of the
--- facade names (a keyboard set apart, tap_hold/ui/keyboards_editor.lua).
--- @param karabiner table Remap facade.
--- @param target table { suffix, current = the action id now }.
--- @param on_picked function (action_id) -> boolean Whether the pick was saved.
--- @return boolean opened
function M.pick_tap(karabiner, target, on_picked)
	local items, admitted = slot_picker_items(karabiner, "tap")
	return require("shortcuts.ui.action_picker").open({
		presentation_id = "tap_hold_action", presentation_suffix = target.suffix, current = target.current, items = items,
	}, function(action_id)
		if type(action_id) ~= "string" or not admitted[action_id] then return false end
		return on_picked(action_id)
	end) == true
end

return M
