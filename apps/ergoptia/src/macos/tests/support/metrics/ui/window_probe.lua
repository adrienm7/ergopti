--- tests/support/metrics/ui/window_probe.lua

--- Small doubles and readers shared by the tests of the statistics windows and
--- of the floating widget.
local M = {}

--- A scheduler that takes every timer and fires none.
function M.idle_scheduler()
	return {
		after = function() return { timer = {} }, true end,
		every = function() return { timer = {} }, true end,
		cancel = function(handle) handle.timer = nil; return true end,
	}
end

--- Keeps the lines written from now on at one level of the loaded logger.
--- @param level string A method of the logger.
--- @return string[] lines Filled as they are written.
function M.lines_of(level)
	local lines = {}
	package.loaded["core.logger.engine.logger"][level] = function(_, template, ...)
		lines[#lines + 1] = string.format(template, ...)
	end
	return lines
end

--- Counts the lines that hold a text.
function M.count(lines, text)
	local found = 0
	for _, line in ipairs(lines) do if line:find(text, 1, true) then found = found + 1 end end
	return found
end

--- Puts the pointer at a place the test may change.
function M.pointer_at(x, y)
	local pointer = { x = x, y = y }
	hs.mouse = hs.mouse or {}
	hs.mouse.absolutePosition = function() return { x = pointer.x, y = pointer.y } end
	return pointer
end

--- A copy of the place and size of a drawing.
function M.box(canvas)
	local frame = canvas.current_frame
	return { x = frame.x, y = frame.y, w = frame.w, h = frame.h }
end

return M
