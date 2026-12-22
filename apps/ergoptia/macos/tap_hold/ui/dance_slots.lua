--- tap_hold/ui/dance_slots.lua

--- ==============================================================================
--- MODULE: Tap-Dance Rows (macOS)
--- DESCRIPTION:
--- The rows of a key's submenu that set its tap dance: one per number of taps,
--- then one per number of taps before a hold, as many as the shared maximum
--- allows. The Tap-Holds menu (menu_tap_holds.lua) opens its own picker for them.
--- ==============================================================================

local Logger = require("core.logger.engine.logger")
local ManifestMenu = require("menu.engine.manifest_menu")
local Defaults = require("keyboard.engine.runtime.defaults")
local COMMAND = require("settings.engine.keys").COMMAND

local M = {}
local LOG = "menu.tap_holds"
local NONE = require("tap_hold.engine.tap_dance_fields").NO_ACTION

--- The action of one slot, "none" when it is empty or cannot be read.
local function slot_of(karabiner, key_id, field)
	local ok, action = pcall(karabiner.get_dance_slot, key_id, field)
	return ok and type(action) == "string" and action or NONE
end

--- Whether a key does anything of its own: a tap, a hold or a tap-dance slot.
--- @param karabiner table The keyboard module.
--- @param key_id string Key id of tap_hold_keys.json.
--- @param tap string The action of its tap.
--- @param hold string The action of its hold.
--- @return boolean
function M.is_configured(karabiner, key_id, tap, hold)
	if tap ~= NONE or hold ~= NONE then return true end
	for _, field in ipairs(Defaults.tap_dance_fields.all) do
		if slot_of(karabiner, key_id, field) ~= NONE then return true end
	end
	return false
end

--- The tap-dance rows of a key.
--- @param karabiner table The keyboard module.
--- @param key_id string Key id of tap_hold_keys.json.
--- @param key_label string Translated key name, for the picker's title.
--- @param open_picker function (target) Opens the slot picker on { slot, id, field,
---   presentation_id, suffix, getter, setter }.
--- @param caption function (action_id) -> text
--- @return table rows
function M.rows(karabiner, key_id, key_label, open_picker, caption)
	local fields = Defaults.tap_dance_fields
	local rows = {}
	local function add(command, field, is_hold, taps)
		local row = ManifestMenu.command_row("tap_hold_dance_slot_rows", command, {
			[command] = function()
				return open_picker({ slot = is_hold and "hold" or "tap", id = key_id, field = field,
					presentation_id = is_hold and "tap_hold_hold_action" or "tap_hold_action",
					suffix = key_label, getter = "get_dance_slot", setter = "set_dance_slot" })
			end,
		}, {
			["tap_hold_dance_taps"] = function() return tostring(taps) end,
			["tap_hold_dance_slot_caption"] = function() return caption(slot_of(karabiner, key_id, field)) end,
		})
		-- A caption one locale breaks costs its row, never the key's tap and hold.
		if row then rows[#rows + 1] = row
		else Logger.error(LOG, "The tap-dance row '%s' of '%s' cannot be drawn.", field, key_id) end
	end
	for count = 2, fields.max_count do add(COMMAND.TAP_HOLD_DANCE_TAP, fields.taps[count], false, count) end
	for count = 2, fields.max_count do add(COMMAND.TAP_HOLD_DANCE_HOLD, fields.holds[count], true, count - 1) end
	return rows
end

return M
