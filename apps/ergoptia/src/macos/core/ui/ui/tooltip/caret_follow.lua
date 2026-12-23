--- core/ui/ui/tooltip/caret_follow.lua

--- ==============================================================================
--- MODULE: Tooltip Caret Follow (macOS)
--- DESCRIPTION:
--- Moves the tooltip on screen when the caret it was drawn at moves, without
--- redrawing it. The renderer says what is on screen and where its caret was
--- read; the caret observer calls back when that caret moved.
---
--- FEATURES & RATIONALE:
--- 1. Only a caret is followed: a tooltip placed by a field's or a window's
---    frame keeps the place it was drawn at.
--- 2. What each canvas was placed with is kept, so a move measures nothing and
---    does not ask for the screen again.
--- 3. An unanswered read ends the watch, as it ends a render's cascade.
--- ==============================================================================

local M = {}
local Logger = require("core.logger.engine.logger")
local LOG = "tooltip_caret_follow"
local Config = require("core.ui.ui.tooltip.config")
local AXResponsiveness = require("onboarding.adapters.accessibility_permission")
local AxCaret = require("core.ui.adapters.ax_caret")
local CaretObserver = require("core.ui.adapters.ax_caret_observer")

-- The renderer whose canvases are moved.
local _renderer = nil
-- The field the last resolved caret anchor was read in, { pid, element }, nil
-- when the anchor is no caret.
local _caret_field = nil
-- What each canvas on screen was placed with: { size, screen, below_stack }.
local _placed = { standard = nil, stacked = nil }

--- Hands over the renderer that owns the canvases and the placement maths.
--- @param renderer table { canvas, stacked_canvas, compute_position, position_below_stack }
function M.attach(renderer)
	_renderer = renderer
end

--- Records the field the placement in progress read its caret in.
--- @param pid number|nil
--- @param element userdata|table|nil Nil when the anchor is no caret.
function M.set_field(pid, element)
	_caret_field = pid ~= nil and element ~= nil and { pid = pid, element = element } or nil
end

--- Moves one canvas on screen, without redrawing it.
--- @param canvas userdata|table
--- @param position table { x, y }
--- @return boolean moved
local function move_canvas(canvas, position)
	local ok, err = pcall(function() canvas:topLeft({ x = position.x, y = position.y }) end)
	if not ok then Logger.error(LOG, "The tooltip could not follow the caret: %s.", tostring(err)) end
	return ok
end

--- Moves the canvases on screen to an anchor.
--- @param anchor table The caret anchor.
--- @return boolean moved
local function move_placed(anchor)
	local stacked, standard = _placed.stacked, _placed.standard
	local moved, below = false, nil
	if stacked and _renderer.stacked_canvas then
		local at = _renderer.compute_position(anchor, stacked.size, stacked.screen)
		moved = move_canvas(_renderer.stacked_canvas, at)
		if standard and standard.below_stack then
			below = { x = at.x, y = at.y, w = stacked.size.w, h = stacked.size.h }
		end
	end
	if standard and _renderer.canvas then
		moved = move_canvas(_renderer.canvas, below
			and _renderer.position_below_stack(below, standard.size, standard.screen)
			or _renderer.compute_position(anchor, standard.size, standard.screen)) or moved
	end
	return moved
end

--- Moves the tooltip on screen to the caret of the field it was drawn for.
--- Called by the caret observer from a timer, never by a key.
--- @param pid number
--- @param element userdata|table
--- @return boolean moved
function M.follow(pid, element)
	if not _placed.standard and not _placed.stacked then return false end
	if AXResponsiveness.frontmost_pid() ~= pid or not AXResponsiveness.is_askable(pid) then return false end
	local anchor, unanswered = AxCaret.of_element(pid, element, Config.layout.max_caret_height)
	if unanswered then
		AXResponsiveness.mark_unanswered(pid)
		CaretObserver.stop()
	end
	return anchor ~= nil and move_placed(anchor)
end

--- Records a canvas now on screen and follows the caret it was placed at.
--- @param name string "standard" or "stacked".
--- @param size table { w, h }
--- @param screen table { x, y, w, h }
--- @param below_stack boolean|nil Whether it continues the hotstring rows.
function M.note_placed(name, size, screen, below_stack)
	_placed[name] = { size = size, screen = screen, below_stack = below_stack == true }
	if _caret_field then CaretObserver.watch(_caret_field.pid, _caret_field.element, M.follow) end
end

--- Records that a canvas left the screen.
--- @param name string "standard" or "stacked".
function M.note_removed(name)
	_placed[name] = nil
	if not _placed.standard and not _placed.stacked then CaretObserver.idle() end
end

return M
