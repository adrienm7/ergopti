--- platform/focus/atspi_caret.lua

--- ==============================================================================
--- MODULE: AT-SPI Caret Rectangle (Linux)
--- DESCRIPTION:
--- The caret of the focused field, on both sides of the resident focus worker's
--- pipe: the worker reads its rectangle from the retained native field, the
--- daemon keeps the last one published, for the tooltip to be placed at.
---
--- FEATURES & RATIONALE:
--- 1. Geometry only: the rectangle comes from character extents, never text.
--- 2. A published rectangle is kept with the identity of the field it was read
---    in, so a caret of a field that lost the focus is never returned for
---    another one. The caller hands the current focus receipt in.
--- ==============================================================================

local M = {}

local Caret = require("core.ui.engine.tooltip.caret")

-- The resident worker's latest caret rectangle, with the identity of its field.
local _last_caret = nil

--- The caret rectangle of the retained focused field, from geometry only: the
--- left edge of the character after the caret, or the right edge of the one
--- before it at the end of the text (_shared/core/ui/engine/tooltip/caret.lua).
--- @param handles table|nil Worker-owned native references.
--- @return table|nil rect { x, y, w = 0, h } in screen pixels.
function M.native_rect(handles)
	if not handles or not handles.focus or type(handles.backend) ~= "table"
		or type(handles.backend.caret_boxes) ~= "function" then return nil end
	local after, before = handles.backend.caret_boxes(handles.focus)
	local rect = Caret.rect_from_boxes(after, before, nil)
	if not rect then return nil end
	return { x = rect.x, y = rect.y, w = 0, h = rect.h }
end

--- Shares the resident worker's latest caret rectangle of the focused field.
--- @param caret table|nil { x, y, w, h, bus, path }, or nil to clear it.
function M.publish(caret)
	_last_caret = caret and { x = caret.x, y = caret.y, w = caret.w, h = caret.h,
		bus = caret.bus, path = caret.path } or nil
end

--- The caret rectangle of the field that holds the focus now, from RAM only.
--- @param snapshot table|nil The current focus receipt (atspi_focus.cached_snapshot()).
--- @return table|nil rect { x, y, w, h } in screen pixels.
function M.cached(snapshot)
	local caret = _last_caret
	if not caret or not snapshot or snapshot.native_bus_name ~= caret.bus
		or snapshot.native_object_path ~= caret.path then return nil end
	return { x = caret.x, y = caret.y, w = caret.w, h = caret.h }
end

return M
