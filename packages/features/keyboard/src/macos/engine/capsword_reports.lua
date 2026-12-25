--- keyboard/engine/capsword_reports.lua

--- ==============================================================================
--- MODULE: CapsWord Reports (macOS)
--- DESCRIPTION:
--- What the other shortcut owners tell the running CapsWord. Its watcher reads the
--- hand's keys; a key sequence swallows its own, and its action's keystrokes are
--- the driver's, which the watcher ignores.
---
--- FEATURES & RATIONALE:
--- 1. One Judge per Key: the keymap tap decides whether a sequence swallows a key,
---    and the watcher's tap may see that key first. A key the sequences decide is
---    left to them, and they hand back the one they let through.
--- 2. Nothing Loaded for It: a report without a running watcher is dropped, so the
---    shortcuts never start the keyboard module.
--- ==============================================================================

local M = {}

local Policy = require("keyboard.engine.caps_word_auto_off")

-- The policy's name of each hs.eventtap modifier. The quoted key keeps "meta"
-- out of the programs the owned runtimes inventory reads after `cmd =`.
local NEUTRAL = { ["cmd"] = "meta", ctrl = "ctrl", alt = "alt", shift = "shift" }

--- Whether a CapsWord runs.
--- @return boolean
function M.running()
	local variables = package.loaded["keyboard.adapters.karabiner.ke_variables"]
	return type(variables) == "table" and variables.capsword_known_active() == true
end

--- Ends the running CapsWord when the policy says so.
--- @param cause_of function (policy) -> string|nil What ends it, for the log.
local function judge(cause_of)
	local watchers = package.loaded["keyboard.engine.runtime.watchers"]
	if type(watchers) ~= "table" or not M.running() then return end
	local cause = cause_of(require("keyboard.engine.capsword_auto_off").policy())
	if cause then watchers.deactivate_capsword_by_action(cause) end
end

--- A sequence is about to run its action. One that starts CapsWord, or stops it,
--- finds it as it was.
--- @param action string Catalogue action id.
function M.action(action)
	judge(function(policy) return Policy.ends_on_action(policy, action) and "action " .. action or nil end)
end

--- A key the sequences had to decide goes on to the application.
--- @param event table hs.eventtap.event of the key-down.
function M.key(event)
	judge(function(policy) return require("keyboard.adapters.capsword_keys").ending_cause(policy, event) end)
end

--- A chord a sequence had swallowed is posted after all.
--- @param modifiers table Its hs.eventtap modifier names.
function M.chord(modifiers)
	local held = {}
	for _, name in ipairs(modifiers) do held[NEUTRAL[name]] = true end
	judge(function(policy) return Policy.ends_on_chord(policy, held) and "shortcut" or nil end)
end

--- Whether the sequences decide a key-down, so the watcher must not judge it.
--- @param event table hs.eventtap.event of a key-down.
--- @return boolean
function M.left_to_sequences(event)
	local sequences = package.loaded["shortcuts.engine.sequences"]
	return type(sequences) == "table" and sequences.decides(event:getKeyCode(), event:getFlags()) == true
end

return M
