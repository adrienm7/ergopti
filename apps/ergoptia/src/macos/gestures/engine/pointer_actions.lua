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
local Timings = require("core.timing.engine.timings")

local LOG = "gestures.pointer_actions"
local OWNER = "pointer_action"

--- How many wheel notches one scroll action turns.
M.SCROLL_NOTCHES = Timings.count("gestures", "scroll_action_notches")

--- A click names its button and count; a scroll its horizontal and vertical
--- direction, as Quartz counts them (left and up are positive).
M.ACTIONS = {
	left_click   = { button = "left", count = 1 },
	middle_click = { button = "middle", count = 1 },
	right_click  = { button = "right", count = 1 },
	double_click = { button = "left", count = 2 },
	scroll_up    = { x = 0, y = 1 },
	scroll_down  = { x = 0, y = -1 },
	scroll_left  = { x = 1, y = 0 },
	scroll_right = { x = -1, y = 0 },
}

--- The real dependencies, required at the first action: the hotstring engine
--- loads after the gesture registry.
--- @return table { synthetic, click, note_click }
local function default_deps()
	return {
		synthetic = require("platform.input.synthetic_input"),
		click = require("platform.input.synthetic_click").click_as,
		note_click = function() require("hotstrings.engine.expander").note_click() end,
	}
end

--- Clicks where the pointer is.
--- @param action string For the log.
--- @param spec table An ACTIONS entry.
--- @param deps table
--- @return boolean done
local function click(action, spec, deps)
	local position = MouseControl.getPos()
	local clicked, detail = deps.click(OWNER, position.x, position.y, spec.button, spec.count)
	if not clicked then
		Logger.error(LOG, "%s was refused: %s.", action, tostring(detail))
		return false
	end
	deps.note_click()
	return true
end

--- Turns the wheel where the pointer is.
--- @param action string For the log.
--- @param spec table An ACTIONS entry.
--- @param deps table
--- @return boolean done
local function scroll(action, spec, deps)
	local event, detail = deps.synthetic.prepare_scroll_event(OWNER,
		spec.x * M.SCROLL_NOTCHES, spec.y * M.SCROLL_NOTCHES)
	local posted = false
	if event then posted, detail = deps.synthetic.post_mouse_event(event) end
	if not posted then Logger.error(LOG, "%s was refused: %s.", action, tostring(detail)) end
	return posted == true
end

--- Runs one pointer action.
--- @param action string An ACTIONS id.
--- @param deps table|nil { synthetic, click, note_click } (tests).
--- @return boolean done
function M.run(action, deps)
	local spec = M.ACTIONS[action]
	if not spec then error("pointer_actions: unknown action '" .. tostring(action) .. "'", 2) end
	deps = deps or default_deps()
	if spec.button then return click(action, spec, deps) end
	return scroll(action, spec, deps)
end

return M
