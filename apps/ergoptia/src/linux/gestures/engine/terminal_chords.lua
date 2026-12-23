--- gestures/engine/terminal_chords.lua

--- ==============================================================================
--- MODULE: Terminal Chords (Linux)
--- DESCRIPTION:
--- Turns the ordinary chord of Copy, Cut and Paste into the focused terminal's
--- own, so that a copy never interrupts the program running in it.
---
--- FEATURES & RATIONALE:
--- 1. Ctrl+C in a terminal is an interrupt. The chords are
---    _shared/shortcuts/data/actions/terminal_chords.toml's.
--- 2. An application nobody could name may be a terminal: its Copy is
---    Ctrl+Insert, which toolkits and browsers copy with and no terminal takes
---    for an interrupt. Its Cut and Paste stay the ordinary ones.
--- 3. A terminal cannot cut what it shows: Cut copies there.
--- ==============================================================================

local M = {}

local Chords = require("_generated.terminal_chords")

-- The chord of Chords.apps each action sends.
local CHORD_OF_ACTION = { copy = "copy", cut = "copy", paste = "paste" }

-- Name the focused application and tell a terminal, once the daemon that knows
-- them has started. Requiring the engine's word_reset.lua here would close an
-- import cycle through the action manager.
local _focused_app, _is_terminal = nil, nil

--- The chord one action sends to the focused application; M.watch comes first.
--- @param action string An action id.
--- @param ordinary string Its chord of actions.toml.
--- @param app_id string|nil Focused application id or WM_CLASS, nil when unknown.
--- @return string|nil combo Nil when this terminal has no chord for it.
function M.combo(action, ordinary, app_id)
	local kind = CHORD_OF_ACTION[action]
	if kind == nil then return ordinary end
	if app_id == nil then return action == "copy" and Chords.unnamed or ordinary end
	if not _is_terminal(app_id) then return ordinary end
	local chords = Chords.apps[app_id:lower():match("([^%.]+)$")] or Chords.fallback
	return chords[kind] ~= "" and chords[kind] or nil
end

--- Tells which application has the focus. The daemon owns it.
--- @param focused_app function fn() -> string|nil
--- @param is_terminal function fn(app_id) -> boolean
function M.watch(focused_app, is_terminal)
	if type(focused_app) ~= "function" then error("the focused application must be a function", 2) end
	if type(is_terminal) ~= "function" then error("the terminal test must be a function", 2) end
	_focused_app, _is_terminal = focused_app, is_terminal
end

--- The chord one action sends now: the ordinary one while nothing tells the
--- focused application.
--- @param action string An action id.
--- @param ordinary string Its chord of actions.toml.
--- @return string|nil combo Nil when the focused terminal has no chord for it.
function M.for_focus(action, ordinary)
	if _focused_app == nil then return ordinary end
	return M.combo(action, ordinary, _focused_app())
end

return M
