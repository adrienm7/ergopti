--- common/keyboard/engine/layers/script_chords.lua

--- ==============================================================================
--- MODULE: Script-Management Chords (shared rules)
--- DESCRIPTION:
--- The rule the macOS and Linux drivers apply to the four script-management
--- chords of common/shortcuts/data/actions/script_chords.json (AltGr, or the right
--- Option key on macOS, with Enter, Backspace, Delete or Escape). Windows
--- applies the same rule in settings/engine/io.ahk (ScriptShortcutSlotRunsAction);
--- {tools.test}/test-script-chords-three-os.cjs pins the three drivers together.
---
--- FEATURES & RATIONALE:
--- 1. A chord belongs to the driver only while its slot runs an action: an
---    unassigned slot, or every slot while the submenu's switch is off, leaves
---    the key combination to the system.
--- 2. While the driver is paused, a chord runs only a script-management action
---    (paused_actions), so a paused driver never fires anything else.
--- 3. Pure: the caller decodes the JSON and hands its table over; nothing here
---    touches a file, a clock or the OS.
--- 4. The tray shows, beside « Suspendre », « Recharger » and « Quitter », the
---    chord of the first slot (catalogue order, the Shortcuts submenu's order)
---    whose chord runs that action (M.hint_slot). Windows mirrors it in
---    common/keyboard/engine/layers/script_chord_hint.ahk; both replay
---    common/tests/corpus/shortcuts/script_chord_hint_vectors.json.
--- 5. A reload while paused carries the chords of pause time as text, because the
---    successor reads a configuration that may have moved them. Windows writes the
---    same text (ScriptShortcutPausedChordsText in settings/engine/io.ahk); the
---    three replay common/tests/corpus/control/paused_chord_vectors.json.
--- ==============================================================================

local M = {}





-- =======================================
-- =======================================
-- ======= 1/ Catalogue validation =======
-- =======================================
-- =======================================

--- Validates the decoded script_chords.json and indexes it.
--- A malformed catalogue raises: a driver without its chords must not boot
--- silently without them.
--- @param document table Decoded script_chords.json.
--- @return table catalogue { slots = array of slot rows in menu order,
---   by_id = slot id -> row, paused_actions = action id -> true }
function M.catalogue(document)
	assert(type(document) == "table" and type(document.slots) == "table" and #document.slots > 0,
		"script chords: the catalogue declares no slot")
	assert(type(document.paused_actions) == "table" and #document.paused_actions > 0,
		"script chords: the catalogue declares no paused action")
	local catalogue = { slots = {}, by_id = {}, paused_actions = {} }
	for _, slot in ipairs(document.slots) do
		assert(type(slot) == "table" and type(slot.id) == "string" and slot.id ~= "",
			"script chords: a slot lacks its id")
		assert(catalogue.by_id[slot.id] == nil, "script chords: duplicate slot " .. slot.id)
		catalogue.slots[#catalogue.slots + 1] = slot
		catalogue.by_id[slot.id] = slot
	end
	for _, action in ipairs(document.paused_actions) do
		assert(type(action) == "string" and action ~= "", "script chords: a paused action is not an id")
		catalogue.paused_actions[action] = true
	end
	return catalogue
end





-- ===========================
-- ===========================
-- ======= 2/ The rule =======
-- ===========================
-- ===========================

--- Whether a slot holding `action` runs it now.
--- @param catalogue table From M.catalogue.
--- @param action string|nil The slot's action id, "none" when unassigned.
--- @param chords_on boolean The submenu's switch ([shortcuts.script_control] chords_enabled).
--- @param paused boolean Whether the driver is paused.
--- @return boolean runs
function M.runs(catalogue, action, chords_on, paused)
	if chords_on ~= true then return false end
	if type(action) ~= "string" or action == "" or action == "none" then return false end
	return paused ~= true or catalogue.paused_actions[action] == true
end

--- The slots a driver must take from the system, running and paused.
--- @param catalogue table From M.catalogue.
--- @param assignments table Slot id -> action id.
--- @param chords_on boolean The submenu's switch.
--- @return table plan { normal = slot id -> true, paused = slot id -> true }
function M.plan(catalogue, assignments, chords_on)
	assert(type(assignments) == "table", "script chords: the plan needs the slot assignments")
	local plan = { normal = {}, paused = {} }
	for _, slot in ipairs(catalogue.slots) do
		local action = assignments[slot.id]
		if M.runs(catalogue, action, chords_on, false) then plan.normal[slot.id] = true end
		if M.runs(catalogue, action, chords_on, true) then plan.paused[slot.id] = true end
	end
	return plan
end

--- The slot whose chord the tray shows beside an action's row: the first slot,
--- in catalogue order, that holds the action and whose chord runs it. Two slots
--- holding the same action show the first; none shows no hint.
--- @param catalogue table From M.catalogue.
--- @param assignments table Slot id -> action id, the chords a press runs now.
--- @param chords_on boolean The submenu's switch.
--- @param action string The action id of the tray row.
--- @return string|nil slot_id
function M.hint_slot(catalogue, assignments, chords_on, action)
	assert(type(assignments) == "table", "script chords: the hint needs the slot assignments")
	assert(type(action) == "string" and action ~= "" and action ~= "none",
		"script chords: the hint needs an action id")
	for _, slot in ipairs(catalogue.slots) do
		local bound = assignments[slot.id]
		if bound == action and M.runs(catalogue, bound, chords_on, false) then return slot.id end
	end
	return nil
end





-- =================================================
-- =================================================
-- ======= 3/ Chords carried across a reload =======
-- =================================================
-- =================================================

-- The line that holds the submenu's switch; every other line is a slot.
local SWITCH_LINE = "chords_enabled"

--- Writes the chords of pause time: the switch, then one `<slot>=<action>` line
--- per slot in catalogue order.
--- @param catalogue table From M.catalogue.
--- @param assignments table Slot id -> action id.
--- @param chords_on boolean The submenu's switch.
--- @return string text
function M.pause_text(catalogue, assignments, chords_on)
	assert(type(assignments) == "table" and type(chords_on) == "boolean", "script chords: nothing to carry")
	local lines = { SWITCH_LINE .. "=" .. (chords_on and "1" or "0") }
	for _, slot in ipairs(catalogue.slots) do
		lines[#lines + 1] = slot.id .. "=" .. assert(assignments[slot.id], "script chords: no action for " .. slot.id)
	end
	return table.concat(lines, "\n") .. "\n"
end

--- Reads what M.pause_text wrote. Every slot and the switch must be there, each
--- action known to this build; anything else raises.
--- @param catalogue table From M.catalogue.
--- @param text string
--- @param is_action function Whether an action id is one the driver runs.
--- @return table assignments Slot id -> action id.
--- @return boolean chords_on
function M.read_pause_text(catalogue, text, is_action)
	assert(type(text) == "string", "script chords: the carried chords are not text")
	local values = {}
	for line in text:gmatch("[^\n]+") do
		local key, value = line:match("^([^=]+)=(.*)$")
		assert(key and (key == SWITCH_LINE or catalogue.by_id[key]), "script chords: a carried line is malformed")
		values[key] = value
	end
	local switch = values[SWITCH_LINE]
	assert(switch == "0" or switch == "1", "script chords: the carried chords lack their switch")
	local assignments = {}
	for _, slot in ipairs(catalogue.slots) do
		local action = values[slot.id]
		assert(action and (action == "none" or is_action(action)), "script chords: no known carried action for " .. slot.id)
		assignments[slot.id] = action
	end
	return assignments, switch == "1"
end

return M
