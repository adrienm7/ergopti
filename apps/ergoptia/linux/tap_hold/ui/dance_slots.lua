--- tap_hold/ui/dance_slots.lua

--- ==============================================================================
--- MODULE: Tap-Dance Rows (Linux)
--- DESCRIPTION:
--- The rows of a key's submenu that set its tap dance: one per number of taps,
--- one per number of taps before a hold, each opening the shared action picker.
--- The Tap-Holds menu (menu_tap_holds.lua) builds them with its own labels, its
--- guard and its outcome.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local ManifestMenu = require("menu.engine.manifest_menu")
local HoldOptions = require("tap_hold.engine.hold_options")
local COMMAND = require("settings.engine.keys").COMMAND
local LOG = "tap_hold.ui.dance_slots"

local M = {}

--- The picker's rows: what a hold can be, for a hold slot, then every tap
--- action by name.
local function picker_items(ports, is_hold)
	local items = is_hold and HoldOptions.picker_items(ports.options, ports.translate, "linux") or {}
	local actions = {}
	for _, id in ipairs(ports.tap_holds.tap_actions()) do
		actions[#actions + 1] = { type = "action", id = id, label = ports.action_label(id, ports.gestures) }
	end
	table.sort(actions, function(left, right) return left.label < right.label end)
	for _, item in ipairs(actions) do items[#items + 1] = item end
	return items
end

--- Opens the shared action picker on one tap-dance slot of a key: a tap slot
--- lists what a tap can be, a hold slot what a hold can be and then every tap
--- action (run once when the hold starts). The picker's « none » row empties the
--- slot, so the key no longer waits for that count.
--- @param ports table See M.rows.
--- @param slot table { entry = the key's catalogue entry, field, is_hold, current }.
--- @return boolean opened
local function pick(ports, slot)
	local changed = ports.changed
	local guard, setter = ports.edit_guard("set_dance_slot")
	if not guard then changed(false) return false end
	local key_id = slot.entry.id
	local ok_picker, Picker = pcall(require, "shortcuts.ui.action_picker.bridge")
	if not ok_picker or type(Picker.open) ~= "function" then
		Logger.error(LOG, "Action picker is unavailable for the tap dance of '%s'.", key_id)
		return false
	end
	local items = picker_items(ports, slot.is_hold)
	if guard() ~= true then changed(false) return false end
	local empty = slot.is_hold and "none" or "__native__"
	return Picker.open({
		presentation_id = slot.is_hold and "tap_hold_hold_action" or "tap_hold_action",
		presentation_suffix = ports.key_label(slot.entry),
		current = slot.current == "" and empty or slot.current,
		allow_native = not slot.is_hold,
		native_label = ports.translate("tap_hold.tap.none"),
		items = items,
	}, function(option)
		if guard() ~= true then changed(false) return false end
		local value = (option == "__native__" or option == "none") and "" or option
		local called, persisted = pcall(setter, key_id, slot.field, value, guard)
		local accepted = called and persisted == true
		changed(accepted)
		return accepted
	end) == true
end

--- What a tap-dance slot does now, as its row shows it.
local function slot_label(ports, slot)
	if slot.current == "" then return "—" end
	for _, option in ipairs(slot.is_hold and ports.options or {}) do
		if option.kind ~= "none" and option.id == slot.current then
			return HoldOptions.label(option, ports.translate, "linux")
		end
	end
	return ports.action_label(slot.current, ports.gestures)
end

--- The tap-dance rows of a key, as many as the shared maximum allows.
--- @param ports table { tap_holds = the manager, options = its hold options,
---   gestures, translate(key), changed(ok), edit_guard(setter_name) -> guard, setter,
---   key_label(entry), action_label(id, gestures) }.
--- @param catalog_entry table The key's entry of the manager's key_catalog().
--- @param entry table The key's fields in force.
--- @param active boolean Whether the key is configured and on.
--- @return table
function M.rows(ports, catalog_entry, entry, active)
	local fields = ports.tap_holds.tap_dance_fields()
	local rows = {}
	local function add(command, field, is_hold, taps)
		local slot = { entry = catalog_entry, field = field, is_hold = is_hold,
			current = active and type(entry[field]) == "string" and entry[field] or "" }
		rows[#rows + 1] = assert(ManifestMenu.command_row("tap_hold_dance_slot_rows", command, {
			[command] = function() return pick(ports, slot) end,
		}, {
			["tap_hold_dance_taps"] = function() return tostring(taps) end,
			["tap_hold_dance_slot_caption"] = function() return slot_label(ports, slot) end,
		}), "the tap-dance slot rows are not declared")
	end
	for count = 2, fields.max_count do add(COMMAND.TAP_HOLD_DANCE_TAP, fields.taps[count], false, count) end
	for count = 2, fields.max_count do add(COMMAND.TAP_HOLD_DANCE_HOLD, fields.holds[count], true, count - 1) end
	return rows
end

return M
