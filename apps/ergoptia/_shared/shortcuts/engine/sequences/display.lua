--- _shared/shortcuts/engine/sequences/display.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Display
--- DESCRIPTION:
--- Names a step, a typed path and a which-key line in the user's language,
--- with the modifier names of the driver's keyboard (Ctrl, Cmd, Option,
--- Super): « Ctrl + K, S », « Cmd + K » and « W: Windows ».
---
--- FEATURES & RATIONALE:
--- 1. Key and modifier names come from the shared key name table
---    (platform/input/keycodes/key_names), the one every menu uses; a letter
---    reads as its capital, a sign as itself.
--- 2. The leader token reads as the leader's own keys when one is set.
--- 3. Pure: the translate and action-label functions are passed in.
--- ==============================================================================

local Grammar = require("shortcuts.engine.sequences.grammar")
local KeyNames = require("platform.input.keycodes.key_names")
local SlotRoles = require("shortcuts.engine.slot_roles")

local M = {}

-- The keys a step can carry that read as a sign rather than a name.
local SIGNS = { period = ".", comma = ",", quote = "'", sc029 = "²" }

--- The visible name of a key id.
local function key_label(driver, key, translate)
	if SIGNS[key] then return SIGNS[key] end
	if #key == 1 then return key:upper() end
	return KeyNames.label(key, driver, translate)
end

--- Names one step.
--- @param driver string "windows", "macos" or "linux".
--- @param step string A step of the grammar.
--- @param translate function Locale key -> text.
--- @param leader string|nil The leader step, for the leader token.
--- @return string
function M.step(driver, step, translate, leader)
	if step == Grammar.data.leader_token then
		if leader ~= nil then return M.step(driver, leader, translate) end
		return translate("shortcut_sequences.leader_unset")
	end
	if step == Grammar.data.cancel_key then return KeyNames.label("escape", driver, translate) end
	local part, reason = Grammar.parse_step(step)
	if part == nil then error("sequence display: " .. tostring(reason), 2) end
	if part.kind == "key" then return key_label(driver, part.key, translate) end
	local native = SlotRoles.native(driver, part.kind == "slot" and step or (step .. "_a"))
	if native == nil then error("sequence display: " .. step .. " has no " .. driver .. " keys", 2) end
	local modifiers = KeyNames.modifiers_label(native.modifiers, driver, translate)
	if part.kind == "modifier" then return modifiers end
	return modifiers .. " + " .. key_label(driver, part.key, translate)
end

--- Names the steps typed so far.
--- @param driver string
--- @param steps table Step strings (the leader token kept).
--- @param translate function
--- @param leader string|nil
--- @return string
function M.path(driver, steps, translate, leader)
	local names = {}
	for index, step in ipairs(steps) do names[index] = M.step(driver, step, translate, leader) end
	return table.concat(names, ", ")
end

--- Names a trigger: its steps, how many times a repeated tap is pressed, and
--- that the two keys of a release are let go together.
--- @param driver string
--- @param trigger string A trigger the grammar parses.
--- @param translate function
--- @param leader string|nil
--- @return string
function M.trigger(driver, trigger, translate, leader)
	local parsed, reason = Grammar.parse(trigger)
	if parsed == nil then error("sequence display: " .. tostring(reason), 2) end
	if parsed.kind == Grammar.RELEASE then
		return M.fill(translate("shortcut_sequences.editor.released"),
			{ keys = KeyNames.modifiers_label(parsed.steps, driver, translate) })
	end
	local keys = M.path(driver, parsed.steps, translate, leader)
	if parsed.kind ~= Grammar.TAPS then return keys end
	return M.fill(translate("shortcut_sequences.editor.times"), { keys = keys, n = tostring(parsed.count) })
end

--- Fills the named placeholders of a translated text ({key}, {label}).
--- @param text string
--- @param values table name -> text.
--- @return string
function M.fill(text, values)
	return (text:gsub("{([%w_]+)}", function(name)
		local value = values[name]
		if value == nil then error("sequence display: no value for {" .. name .. "}", 3) end
		return value
	end))
end

--- One line of the which-key list.
--- @param driver string
--- @param entry table A session hint { step, action?, group?, prefix? }.
--- @param translate function
--- @param action_label function Action id -> its name.
--- @return string
function M.hint_line(driver, entry, translate, action_label)
	local label
	if entry.action then
		label = action_label(entry.action)
	else
		label = entry.group or translate("shortcut_sequences.group_unnamed")
	end
	return M.fill(translate("shortcut_sequences.hint_line"), { key = M.step(driver, entry.step, translate), label = label })
end

return M
