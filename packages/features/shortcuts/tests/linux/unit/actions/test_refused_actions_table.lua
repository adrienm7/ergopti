--- tests/unit/shortcuts/actions/test_refused_actions_table.lua

--- ==============================================================================
--- MODULE: Actions Each Lua Driver Refuses Tests
--- DESCRIPTION:
--- What the picker shows for the actions a driver leaves to the other systems:
--- the reason the user reads under each grayed row, and where that row sits
--- among the offered ones. Each run below is a stretch of the picker, the
--- offered action in brackets and the refused ones around it.
--- ==============================================================================

local helpers = require("tests.helpers")

local Refused = require("shortcuts.engine.actions.refused_actions")
local EveryAction = require("shortcuts.engine.actions.every_action")
local Catalogue = require("shortcuts.engine.actions.catalogue")

local PREFIX = "platform_reason."

-- macOS: reason (without its prefix) -> the actions it explains.
local MAC_REASONS = {
	action_window_switching_is_not_macos = "app_switcher app_window_previous win_prev win_next",
	action_shortcut_is_a_modifier_chord_here = "copy paste cut undo redo select_all find",
	action_word_deletion_modifier_differs = "ctrl_backspace ctrl_delete",
	action_window_level_is_its_applications_on_macos = "always_on_top_toggle",
	action_spaces_and_desktops_are_one_thing = "desktop_prev desktop_next desktop_prev_wrap desktop_next_wrap",
	action_spaces_are_edited_in_mission_control = "desktop_new desktop_close",
	action_window_overview_is_each_systems = "task_view",
	action_media_stop_key_is_not_on_macos = "track_stop",
	action_recording_starts_from_the_capture_tool = "screen_record",
	action_copilot_is_windows = "copilot",
	action_bluetooth_power_is_not_public_on_macos = "bluetooth_toggle",
	action_notifications_are_cleared_from_their_centre = "clear_notifications",
	action_do_not_disturb_is_not_public = "do_not_disturb_toggle",
	action_download_mark_is_each_systems = "unblock_file_selection",
	action_take_note_uses_notepad = "take_note",
	action_same_action_under_another_name = "one_shot_shift caps_word caps_lock",
	debug_surface_is_each_drivers_own = "open_window_spy open_list_vars open_key_history",
}

local MAC_RUNS = {
	"[lookup] app_switcher",
	"[app_previous_screen] app_window_previous",
	"copy paste [paste_plain] cut undo redo select_all find",
	"[opt_backspace] ctrl_backspace",
	"[opt_delete_fwd] ctrl_delete",
	"win_prev win_next [win_app_prev]",
	"[window_screen_right] always_on_top_toggle",
	"[app_expose] desktop_prev desktop_next desktop_prev_wrap desktop_next_wrap desktop_new desktop_close task_view",
	"[track_prev] track_stop",
	"[screenshot_fullscreen_save] screen_record",
	"[notification_center] copilot",
	"[wifi_toggle] bluetooth_toggle",
	"[eject_all_disks] clear_notifications do_not_disturb_toggle",
	"[remove_quarantine_selection] unblock_file_selection",
	"[clipboard_history] take_note",
	"one_shot_shift caps_word [space] caps_lock",
	"[open_console] open_window_spy open_list_vars open_key_history",
}

local LINUX_REASONS = {
	action_lookup_is_macos_dictionary = "lookup",
	action_dictation_is_not_in_linux_desktops = "dictation",
	action_application_switching_is_macos = "system_app_switcher app_previous app_previous_screen cmd_shift_tab",
	action_same_action_under_another_name = "alt_tab_windows capsword sticky_shift",
	action_shortcut_is_a_modifier_chord_here = "save",
	action_word_deletion_modifier_differs = "opt_backspace opt_delete_fwd",
	action_line_deletion_is_macos = "cmd_delete_fwd",
	action_app_windows_unreachable_on_wayland = "win_app_prev win_app_next",
	action_spaces_and_desktops_are_one_thing = "space_prev space_next space_prev_wrap space_next_wrap",
	action_window_overview_is_each_systems = "mission_control app_expose task_view",
	action_desktop_count_belongs_to_the_desktop = "desktop_new desktop_close",
	action_recording_starts_from_the_capture_tool = "screen_record",
	action_copilot_is_windows = "copilot",
	layer_spotlight_is_macos = "spotlight",
	action_apple_shortcuts_are_macos = "run_apple_shortcut",
	action_download_mark_is_each_systems = "remove_quarantine_selection unblock_file_selection",
	action_mirroring_is_the_systems_projection_menu = "display_mirror_toggle",
	action_navigation_layer_switch_is_karabiner = "layer_on layer_off",
	debug_surface_is_each_drivers_own = "open_console open_window_spy open_list_vars open_key_history",
}

local LINUX_RUNS = {
	"[scroll_right] lookup",
	"[app_switcher] system_app_switcher app_previous app_previous_screen",
	"[app_window_previous] alt_tab_windows",
	"[alt_tab_monitor] cmd_shift_tab",
	"[find] save",
	"[delete] opt_backspace",
	"[ctrl_backspace] opt_delete_fwd",
	"[delete_line_end] cmd_delete_fwd",
	"[win_next] win_app_prev win_app_next",
	"space_prev space_next space_prev_wrap space_next_wrap mission_control app_expose [desktop_prev]",
	"[desktop_next_wrap] desktop_new desktop_close task_view",
	"[screenshot_fullscreen_save] screen_record",
	"[notification_center] copilot spotlight",
	"[menu_command] run_apple_shortcut",
	"remove_quarantine_selection unblock_file_selection [make_executable_selection]",
	"[activity_simulation] display_mirror_toggle",
	"[speak_selection] dictation",
	"[caps_lock] layer_on layer_off capsword sticky_shift",
	"[script_quit] open_console open_window_spy open_list_vars open_key_history",
}

--- The id -> full reason key map a reason table states.
local function reasons_by_id(table_by_reason)
	local out, count = {}, 0
	for reason, ids in pairs(table_by_reason) do
		for id in ids:gmatch("%S+") do
			assert(out[id] == nil, "an action has one reason: " .. id)
			out[id] = PREFIX .. reason
			count = count + 1
		end
	end
	return out, count
end

--- The offered anchors and the whole expected sequence of the runs.
local function read_runs(runs)
	local offered, sequence = {}, {}
	for _, run in ipairs(runs) do
		for word in run:gmatch("%S+") do
			local anchor = word:match("^%[(.+)%]$")
			if anchor then offered[#offered + 1] = { type = "action", id = anchor, label = anchor } end
			sequence[#sequence + 1] = anchor or word
		end
	end
	return offered, sequence
end

local function offered_by(catalogue)
	local out = {}
	for id in pairs(catalogue.actions) do out[id] = true end
	for _, item in ipairs(catalogue.sg_items) do
		if item.kind == "action" then out[item.id] = true end
	end
	for _, id in ipairs(catalogue.ax_items) do out[id] = true end
	return out
end

local DRIVERS = {
	{ name = "macOS", key = "hs", reasons = MAC_REASONS, runs = MAC_RUNS },
	{ name = "Linux", key = "linux", reasons = LINUX_REASONS, runs = LINUX_RUNS },
}

helpers.describe("actions a Lua driver refuses", function()

	for _, driver in ipairs(DRIVERS) do
		helpers.it("refused-actions: " .. driver.name .. " grays each one in place with its reason", function()
			local offered, sequence = read_runs(driver.runs)
			local reasons, count = reasons_by_id(driver.reasons)
			local complete = EveryAction.complete(offered, driver.key, function(key) return key end)
			local ids = {}
			for index, item in ipairs(complete) do
				ids[index] = item.id
				if item.disabled then
					helpers.assert_eq(item.hint, reasons[item.id], item.id)
					helpers.assert_eq(item.label, "sg_actions." .. item.id)
				end
			end
			helpers.assert_eq(ids, sequence)
			helpers.assert_eq(#complete - #offered, count, "every refused action is listed")
			helpers.assert_eq(#Refused[driver.key], count, "and no other")
		end)

		helpers.it("refused-actions: " .. driver.name .. " refuses nothing it offers, beside offered ones", function()
			local offered = offered_by(Catalogue.for_platform(driver.key))
			local anchors = read_runs(driver.runs)
			for _, item in ipairs(anchors) do
				helpers.assert_eq(offered[item.id], true, "an anchor is offered: " .. item.id)
			end
			for id in pairs(reasons_by_id(driver.reasons)) do
				helpers.assert_nil(offered[id], "refused and offered at once: " .. id)
			end
		end)

		helpers.it("refused-actions: " .. driver.name .. " reasons and names are translated", function()
			local i18n = require("core.i18n.engine.i18n")
			for id, key in pairs(reasons_by_id(driver.reasons)) do
				helpers.assert_true(i18n.get(key) ~= key, "no text for " .. key)
				helpers.assert_true(i18n.get("sg_actions." .. id) ~= "sg_actions." .. id, "no name for " .. id)
			end
		end)
	end

end)
