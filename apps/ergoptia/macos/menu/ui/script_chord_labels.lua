--- menu/ui/script_chord_labels.lua

--- ==============================================================================
--- MODULE: Script Chord Labels
--- DESCRIPTION:
--- Names each script-management chord the way this driver's menus show it,
--- with the modifier the system receives: « Opt droit + Entrée », whether the
--- physical right Option key sends it or, with the advised Karabiner remap,
--- the physical right Command key (script_control.chord_holder).
--- The Shortcuts submenu labels its slot rows with it and the tray shows it
--- beside « Suspendre », « Recharger » and « Quitter », so both read the same.
--- ==============================================================================

local M = {}
local i18n = require("core.i18n.engine.i18n")

-- Chord holder (script_control.CHORD_HOLDER) -> slot id
-- (_shared/shortcuts/data/actions/script_chords.json) -> label key.
local LABEL_KEYS = {
	right_option = {
		script_altgr_enter     = "sg_labels.script_ropt_return",
		script_altgr_backspace = "sg_labels.script_ropt_backspace",
		script_altgr_delete    = "sg_labels.script_ropt_delete",
		script_altgr_escape    = "sg_labels.script_ropt_escape",
	},
}

--- The localized name of a chord slot, pressed with a holder key.
--- @param slot_id string A slot of script_chords.json; any other id raises.
--- @param holder string "right_option"; any other value raises.
--- @return string label
function M.label(slot_id, holder)
	local keys = LABEL_KEYS[holder]
	if keys == nil then error("script chord labels: unknown holder " .. tostring(holder), 2) end
	local key = keys[slot_id]
	if key == nil then error("script chord labels: unknown slot " .. tostring(slot_id), 2) end
	return i18n.get(key)
end

return M
