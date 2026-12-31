--- tap_hold/ui/dance_rows.lua

--- ==============================================================================
--- MODULE: Tap-Dance Rows (macOS menu)
--- DESCRIPTION:
--- The rows of a key's submenu that set what several taps do, and what a hold
--- after some taps does: one per count, as many as the shared maximum allows
--- (common/tap_hold/data/shared_file.toml [tap_dance]).
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Defaults = require("keyboard.engine.runtime.defaults")
local ManifestMenu = require("menu.engine.manifest_menu")
local ConfigKeys = require("settings._generated.keys")
local SettingEditors = require("keyboard.engine.setting_editors")

local LOG = "menu.tap_holds"
local NONE, EMPTY = "none", "—"

--- The action of one slot; a slot that cannot be read shows none.
local function action_of(karabiner, key_id, field)
	local ok, action = pcall(karabiner.get_dance_slot, key_id, field)
	return ok and type(action) == "string" and action or NONE
end

--- The fields of every slot.
--- @return table
function M.fields()
	return Defaults.tap_dance_fields.all
end

--- Whether a key has a tap dance.
--- @param karabiner table The karabiner module.
--- @param key_id string Key id of tap_hold_keys.json.
--- @return boolean
function M.any_set(karabiner, key_id)
	for _, field in ipairs(M.fields()) do
		if action_of(karabiner, key_id, field) ~= NONE then return true end
	end
	return false
end

--- Whether a key is often pressed several times in a row.
--- @param key_id string Key id of tap_hold_keys.json.
--- @return boolean
function M.is_risky(key_id)
	return Defaults.tap_dance_risky_keys[key_id] == true
end

--- The tap-dance rows of a key: one per number of taps, then one per number of
--- taps before a hold, as many as the shared maximum allows.
--- @param karabiner table The karabiner module.
--- @param key_id string Key id of tap_hold_keys.json.
--- @param label_of function(action_id) -> string The menu's name of an action.
--- @param open function(slot) Opens the menu's action picker on one slot.
--- @return table rows
function M.build(karabiner, key_id, label_of, open)
	local fields = Defaults.tap_dance_fields
	local rows = {}
	local function add(command, field, is_hold, taps)
		local current = action_of(karabiner, key_id, field)
		local function pick()
			return open({ slot = is_hold and "hold" or "tap", field = field,
				presentation_id = is_hold and "tap_hold_hold_action" or "tap_hold_action",
				getter = "get_dance_slot", setter = "set_dance_slot" })
		end
		SettingEditors.offer({ family = "tap_hold", key = key_id, slot = field }, pick)
		local row = ManifestMenu.command_row("tap_hold_dance_slot_rows", command, { [command] = pick }, {
			["tap_hold_dance_taps"] = function() return tostring(taps) end,
			["tap_hold_dance_slot_caption"] = function()
				return current == NONE and EMPTY or label_of(current)
			end,
		})
		-- A caption one locale breaks costs its row, never the key's tap and hold.
		if row then
			rows[#rows + 1] = row
		else
			Logger.error(LOG, "The tap-dance row '%s' of '%s' cannot be drawn.", field, key_id)
		end
	end
	for count = 2, fields.max_count do add(ConfigKeys.COMMAND.TAP_HOLD_DANCE_TAP, fields.taps[count], false, count) end
	for count = 2, fields.max_count do add(ConfigKeys.COMMAND.TAP_HOLD_DANCE_HOLD, fields.holds[count], true, count - 1) end
	return rows
end

return M
