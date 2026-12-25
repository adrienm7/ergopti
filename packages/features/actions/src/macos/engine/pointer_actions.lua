--- gestures/engine/pointer_actions.lua

--- ==============================================================================
--- MODULE: Pointer Actions (macOS)
--- DESCRIPTION:
--- The actions of the shared catalogue that click or turn the wheel where the
--- pointer is: one left, right or middle click, a double click and the four
--- scroll directions.
---
--- FEATURES & RATIONALE:
--- 1. One owner of the native events: the clicks go through
---    platform/input/synthetic_click.lua and the wheel through
---    platform/input/synthetic_input.lua, which tag them as Ergopti's own.
--- 2. No borrowed modifier: both send their events without modifiers, so the
---    Ctrl of the shortcut that fired the action cannot turn a scroll into a
---    zoom or a click into a context menu.
--- 3. A click moves the caret: the hotstring engine is told, as for a physical
---    click, so an expansion never erases text typed somewhere else.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local MouseControl = require("shortcuts.adapters.mouse_control")
local SharedActions = require("shortcuts.engine.actions.pointer_actions")
local Timings = require("core.timing.engine.timings")

local LOG = "gestures.pointer_actions"
local OWNER = "pointer_action"

-- The horizontal and vertical direction of each turn of the wheel, as Quartz
-- counts them: left and up are positive.
local WHEEL_DIRECTIONS = {
	up = { x = 0, y = 1 }, down = { x = 0, y = -1 }, left = { x = 1, y = 0 }, right = { x = -1, y = 0 },
}

--- Clicks where the pointer is.
--- @param action string For the log.
--- @param spec table Its shared entry.
--- @param deps table
--- @return boolean done
local function click(action, spec, deps)
	local click_as = deps.click or require("platform.input.synthetic_click").click_as
	local position = MouseControl.getPos()
	local clicked, detail = click_as(OWNER, position.x, position.y, spec.button, spec.count)
	if not clicked then
		Logger.error(LOG, "%s was refused: %s.", action, tostring(detail))
		return false
	end
	deps.note_click()
	return true
end

--- Turns the wheel where the pointer is.
--- @param action string For the log.
--- @param spec table Its shared entry.
--- @param deps table
--- @return boolean done
local function scroll(action, spec, deps)
	local synthetic = deps.synthetic or require("platform.input.synthetic_input")
	local direction, notches = WHEEL_DIRECTIONS[spec.wheel], Timings.count("gestures", "scroll_action_notches")
	local event, detail = synthetic.prepare_scroll_event(OWNER, direction.x * notches, direction.y * notches)
	local posted = false
	if event then posted, detail = synthetic.post_mouse_event(event) end
	if not posted then Logger.error(LOG, "%s was refused: %s.", action, tostring(detail)) end
	return posted == true
end

--- Runs one pointer action.
--- @param action string An id of the shared pointer actions.
--- @param deps table { note_click = fn(), synthetic|nil, click|nil (tests) }. The
---   hotstring engine is handed in: it loads this driver's actions itself.
--- @return boolean done
function M.run(action, deps)
	local spec = assert(SharedActions.ACTIONS[action], "pointer_actions: unknown action")
	if spec.button then return click(action, spec, deps) end
	return scroll(action, spec, deps)
end

return M
