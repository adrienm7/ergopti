--- tap_hold/ui/dance_rows.lua

--- ==============================================================================
--- MODULE: Tap-Dance Rows (Linux tray)
--- DESCRIPTION:
--- The rows of a key's submenu that set what several taps do, and what a hold
--- after some taps does: one per count, as many as the shared maximum allows
--- (common/tap_hold/data/shared_file.toml [tap_dance]).
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local HoldOptions = require("tap_hold.engine.hold_options")
local Keys = require("settings._generated.keys")
local ManifestMenu = require("menu.engine.manifest_menu")
local SettingEditors = require("keyboard.engine.setting_editors")

local LOG = "tap_hold.ui.dance_rows"

--- What a slot can be set to: every tap action, after the holds for a hold.
--- @param view table See M.build.
--- @param is_hold boolean Whether the slot is a hold.
--- @return table
local function picker_items(view, is_hold)
	local items = {}
	if is_hold then items = HoldOptions.picker_items(view.options, view.i18n, "linux") end
	local actions = {}
	for _, id in ipairs(view.manager.tap_actions()) do
		actions[#actions + 1] = { type = "action", id = id, label = view.action_label(id) }
	end
	table.sort(actions, function(left, right) return left.label < right.label end)
	for _, item in ipairs(actions) do items[#items + 1] = item end
	return items
end

--- Opens the shared action picker on one tap-dance slot of a key: a tap
--- slot lists what a tap can be, a hold slot what a hold can be and then
--- every tap action (run once when the hold starts). The picker's « none »
--- row empties the slot, so the key no longer waits for that count.
--- @param view table What this menu lends: see menu_tap_holds.lua.
--- @param catalog_entry table The key's entry of the manager's key_catalog().
--- @param field string The slot's field (shared_file.toml [tap_dance]).
--- @param is_hold boolean Whether the slot is a hold.
--- @param current string The slot's value now, "" when empty.
--- @return boolean opened
local function pick(view, catalog_entry, field, is_hold, current)
	local guard, setter = view.edit_guard("set_dance_slot")
	if not guard then view.changed(false); return false end
	local key_id = catalog_entry.id
	local ok_picker, Picker = pcall(require, "shortcuts.ui.action_picker.bridge")
	if not ok_picker or type(Picker.open) ~= "function" then
		Logger.error(LOG, "Action picker is unavailable for the tap dance of '%s'.", key_id)
		return false
	end
	local items = picker_items(view, is_hold)
	if guard() ~= true then view.changed(false); return false end
	return Picker.open({
		presentation_id = is_hold and "tap_hold_hold_action" or "tap_hold_action",
		presentation_suffix = view.key_label(catalog_entry),
		current = current == "" and (is_hold and "none" or "__native__") or current,
		allow_native = not is_hold,
		native_label = view.i18n("tap_hold.tap.none"),
		items = items,
	}, function(option)
		if guard() ~= true then view.changed(false); return false end
		local value = (option == "__native__" or option == "none") and "" or option
		local called, persisted = pcall(setter, key_id, field, value, guard)
		local accepted = called and persisted == true
		view.changed(accepted)
		return accepted
	end) == true
end

--- What a tap-dance slot does now, as its row shows it.
--- @param view table See M.build.
--- @param value string The slot's value, "" when empty.
--- @param is_hold boolean Whether the slot is a hold.
--- @return string
local function slot_label(view, value, is_hold)
	if value == "" then return "—" end
	if is_hold then
		for _, option in ipairs(view.options) do
			if option.kind ~= "none" and option.id == value then return HoldOptions.label(option, view.i18n, "linux") end
		end
	end
	return view.action_label(value)
end

--- The tap-dance rows of a key: one per number of taps, then one per number
--- of taps before a hold, as many as the shared maximum allows.
--- @param view table What this menu lends: see menu_tap_holds.lua.
--- @param catalog_entry table The key's entry of the manager's key_catalog().
--- @param entry table The key's fields in force.
--- @param active boolean Whether the key is configured and on.
--- @return table
function M.build(view, catalog_entry, entry, active)
	local fields = view.manager.tap_dance_fields()
	local rows = {}
	local function add(command, field, is_hold, taps)
		local value = active and type(entry[field]) == "string" and entry[field] or ""
		local function open() return pick(view, catalog_entry, field, is_hold, value) end
		SettingEditors.offer({ family = "tap_hold", key = catalog_entry.id, slot = field }, open)
		rows[#rows + 1] = assert(ManifestMenu.command_row("tap_hold_dance_slot_rows", command, { [command] = open }, {
			["tap_hold_dance_taps"] = function() return tostring(taps) end,
			["tap_hold_dance_slot_caption"] = function() return slot_label(view, value, is_hold) end,
		}), "the tap-dance slot rows are not declared")
	end
	for count = 2, fields.max_count do add(Keys.COMMAND.TAP_HOLD_DANCE_TAP, fields.taps[count], false, count) end
	for count = 2, fields.max_count do add(Keys.COMMAND.TAP_HOLD_DANCE_HOLD, fields.holds[count], true, count - 1) end
	return rows
end

return M
