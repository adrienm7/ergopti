--- core/ui/adapters/ax_caret.lua

--- ==============================================================================
--- MODULE: Accessibility Caret Resolver (macOS)
--- DESCRIPTION:
--- Finds where the frontmost application's caret is, through Accessibility: the
--- cascade the tooltip renderer places its canvas from.
---
--- FEATURES & RATIONALE:
--- 1. Cheapest first: the selected range, then the insertion line, then the
---    field's frame. The source that last answered for an application is asked
---    first next time (_shared/core/ui/engine/tooltip/caret.lua).
--- 2. At most one unanswered read: each one holds the main thread for the whole
---    messaging timeout, so the first one stops the cascade and is reported.
--- 3. Electron and Chromium expose their caret only once their tree is on
---    (core/ui/adapters/ax_web_accessibility.lua), asked before the first read.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local LOG = "ax_caret"
local AXResponsiveness = require("onboarding.adapters.accessibility_permission")
local SharedCaret = require("core.ui.engine.tooltip.caret")
local WebAccessibility = require("core.ui.adapters.ax_web_accessibility")
local CaretObserver = require("core.ui.adapters.ax_caret_observer")
local Timings = require("core.timing.engine.timings")




-- =============================================
-- =============================================
-- ======= 1/ Reads and memory =================
-- =============================================
-- =============================================

-- Raised inside the AX cascade to stop it at the first unanswered read: each
-- one holds the main thread for the whole messaging timeout, and the cascade
-- asked up to seven (2515 ms, field run 2026-10-31)
local UNANSWERED_SENTINEL = {}

--- Reads one AX value and stops the cascade at an unanswered read.
--- @param element userdata|table AX element.
--- @param method string attributeValue or parameterizedAttributeValue.
--- @return any value
local function ax_read(element, method, ...)
	local value, err = element[method](element, ...)
	if value == nil and type(err) == "string" and err:find(AXResponsiveness.UNANSWERED_ERROR, 1, true) then
		error(UNANSWERED_SENTINEL, 0)
	end
	return value
end

-- The caret sources of the cascade, in their default order: the collapsed
-- selected range (one bounds read, plus its neighbours when it has no box),
-- then the insertion line. The field's frame comes last, as the coarse box.
local AX_CARET_LAYERS = { "selected_range", "line" }

-- The source that last located each application's caret, asked first next
-- time ([tooltip] caret_layer_memory_ms), so an application that answers only
-- the line is not asked the range first on every render.
local _caret_memory = nil

--- The per-application caret source memory, created on first use.
--- @return table
local function caret_memory()
	if _caret_memory == nil then
		_caret_memory = SharedCaret.new_memory(Timings.ms("tooltip", "caret_layer_memory_ms"),
			CaretObserver.now_ms)
	end
	return _caret_memory
end




-- =============================================
-- =============================================
-- ======= 2/ Caret sources ====================
-- =============================================
-- =============================================

--- One AXBoundsForRange box, or nil.
--- @param element userdata|table Focused AX element.
--- @param location number Range start.
--- @param length number Range length.
--- @return table|nil { x, y, w, h }
local function range_box(element, location, length)
	if location < 0 then return nil end
	local bounds = ax_read(element, "parameterizedAttributeValue", "AXBoundsForRange", { location = location, length = length })
	if type(bounds) ~= "table" then return nil end
	-- A caret box may come without a width: the caret's left edge is its x.
	return { x = bounds.x, y = bounds.y, w = bounds.w or 0, h = bounds.h }
end

--- The caret of the selected range. Chromium, Electron and AppKit at a line
--- end answer a zero-length range with no box or a zero-height one: the
--- previous character's right edge (unless it is a line break, whose box is on
--- the line above), else the next character's left edge, stands in.
--- @param element userdata|table Focused AX element.
--- @param max_height number Shared max_caret_height.
--- @return table|nil anchor
local function selected_range_caret(element, max_height)
	local text_range = ax_read(element, "attributeValue", "AXSelectedTextRange")
	if type(text_range) ~= "table" or type(text_range.location) ~= "number" then return nil end
	local location = text_range.location
	local rect = SharedCaret.rect_from_boxes(range_box(element, location, 0), nil, nil)
	if not rect then
		local previous = nil
		if location > 0 then
			local before = ax_read(element, "parameterizedAttributeValue", "AXStringForRange", { location = location - 1, length = 1 })
			if type(before) == "string" and not before:find("[\r\n]") then previous = range_box(element, location - 1, 1) end
		end
		rect = SharedCaret.rect_from_boxes(nil, previous, nil)
			or SharedCaret.rect_from_boxes(nil, nil, range_box(element, location, 1))
	end
	if rect and SharedCaret.is_plausible(rect, nil, max_height)
		and rect.h < max_height then
		return { x = rect.x, y = rect.y, h = rect.h, type = "caret" }
	end
	return nil
end

--- The caret's insertion line, for fields whose range has no bounds at all.
--- @param element userdata|table Focused AX element.
--- @param max_height number Shared max_caret_height.
--- @return table|nil anchor
local function insertion_line_caret(element, max_height)
	local line_number = ax_read(element, "attributeValue", "AXInsertionPointLineNumber")
	if not line_number then return nil end
	local line_range = ax_read(element, "parameterizedAttributeValue", "AXRangeForLine", line_number)
	if not line_range then return nil end
	local bounds = ax_read(element, "parameterizedAttributeValue", "AXBoundsForRange", line_range)
	if bounds and type(bounds) == "table" and bounds.x and bounds.y and bounds.h and bounds.h > 0 and bounds.h < max_height then
		return { x = bounds.x, y = bounds.y, h = bounds.h, type = "caret" }
	end
	return nil
end




-- =============================================
-- =============================================
-- ======= 3/ Cascade ==========================
-- =============================================
-- =============================================

-- Applications whose caret no source located, logged once each so a tooltip
-- placed by the field's frame is never a silent coarse placement.
local _coarse_logged = {}
local _coarse_logged_count = 0

--- Logs once per application that its caret could not be located.
--- @param pid number|nil
local function note_coarse(pid)
	if pid == nil or _coarse_logged[pid] then return end
	if _coarse_logged_count >= 64 then _coarse_logged, _coarse_logged_count = {}, 0 end
	_coarse_logged[pid], _coarse_logged_count = true, _coarse_logged_count + 1
	Logger.info(LOG, "No caret source answered for PID %s; the tooltip follows the focused field's frame.", tostring(pid))
end

--- Whether an error of the cascade is an unanswered read.
--- @param err any
--- @return boolean
local function is_unanswered(err)
	return err == UNANSWERED_SENTINEL
		or (type(err) == "string" and err:find(AXResponsiveness.UNANSWERED_ERROR, 1, true) ~= nil)
end

--- The caret anchor of one element, the source that answered last time first.
--- @param pid number|nil Application, the memory's key.
--- @param element userdata|table Focused AX element.
--- @param max_height number Shared max_caret_height.
--- @return table|nil anchor
local function caret_of_element(pid, element, max_height)
	local memory = caret_memory()
	for _, layer in ipairs(memory.order(pid, AX_CARET_LAYERS)) do
		local anchor = layer == "selected_range" and selected_range_caret(element, max_height)
			or (layer == "line" and insertion_line_caret(element, max_height) or nil)
		if anchor then
			memory.remember(pid, layer)
			return anchor
		end
	end
	memory.forget(pid)
	return nil
end

--- Resolves the caret, line or input-box anchor through Accessibility.
--- @param pid number|nil Frontmost application's pid, the memory's key.
--- @param max_height number Shared max_caret_height.
--- @return table|nil anchor
--- @return boolean unanswered True when the application left a read unanswered.
--- @return userdata|table|nil element The field of a caret anchor.
local function resolve_anchor(pid, max_height)
	local ok, position, element = pcall(function()
		local ax_engine = require("hs.axuielement")
		local focused_element = ax_read(ax_engine.systemWideElement(), "attributeValue", "AXFocusedUIElement")
		if not focused_element then return nil end

		local anchor = caret_of_element(pid, focused_element, max_height)
		if anchor then return anchor, focused_element end

		local container_frame = ax_read(focused_element, "attributeValue", "AXFrame")
		if container_frame and type(container_frame) == "table" and container_frame.x and container_frame.y and container_frame.w and container_frame.h then
			note_coarse(pid)
			return { x = container_frame.x + container_frame.w / 2, y = container_frame.y + container_frame.h, h = 0, type = "input_box" }
		end

		return nil
	end)
	if not ok then return nil, is_unanswered(position), nil end
	if type(position) ~= "table" then return nil, false, nil end
	return position, false, element
end

--- Reads again the caret of a field the last resolution located one in.
--- @param pid number Its application.
--- @param element userdata|table The field resolve() returned.
--- @param max_height number Shared max_caret_height, in screen points.
--- @return table|nil anchor { x, y, h, type }
--- @return boolean unanswered True when the application left a read unanswered.
function M.of_element(pid, element, max_height)
	local ok, anchor = pcall(caret_of_element, pid, element, max_height)
	if ok then return anchor, false end
	local unanswered = is_unanswered(anchor)
	if not unanswered then Logger.error(LOG, "The moved caret could not be read: %s.", tostring(anchor)) end
	return nil, unanswered
end

--- Resolves the caret anchor of the frontmost application.
--- @param pid number|nil Its pid; nil when unknown, which only skips the switch.
--- @param max_height number Shared max_caret_height, in screen points.
--- @return table|nil anchor { x, y, h, type } with type "caret" or "input_box".
--- @return boolean unanswered True when the application left a read unanswered.
--- @return userdata|table|nil element The field of a caret anchor, to follow it.
function M.resolve(pid, max_height)
	if pid ~= nil and WebAccessibility.ensure(pid, AXResponsiveness.UNANSWERED_ERROR) == "unanswered" then
		return nil, true, nil
	end
	return resolve_anchor(pid, max_height)
end

return M
