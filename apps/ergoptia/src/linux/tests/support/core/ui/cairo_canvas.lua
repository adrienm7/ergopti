--- tests/support/core/ui/cairo_canvas.lua

--- ==============================================================================
--- MODULE: Recording Cairo Context (Linux tests)
--- DESCRIPTION:
--- A cairo context that keeps the state of a real one (operator, source, path,
--- transform) and records what each paint, fill, stroke and text leaves on its
--- surface, so a test reads a drawing instead of a list of calls.
--- ==============================================================================

local M = {}

--- Adds the operations that change the state and draw nothing.
--- @param cr table
--- @param state table
local function add_state(cr, state)
	--- Adds one figure to the path, where the transform puts it.
	local function add(...)
		local figure = { ... }
		if state.at then figure.at = { state.at[1], state.at[2], state.at[3] } end
		state.path[#state.path + 1] = figure
	end
	function cr:set_operator(operator) state.operator = operator end
	function cr:set_source_rgba(r, g, b, a) state.colour = { r, g, b, a } end
	function cr:set_line_width(width) state.width = width end
	function cr:translate(x, y)
		local at = state.at or { 0, 0, 0 }
		state.at = { at[1] + x, at[2] + y, at[3] }
	end
	function cr:rotate(angle)
		local at = state.at or { 0, 0, 0 }
		state.at = { at[1], at[2], at[3] + angle }
	end
	function cr:new_sub_path() add("start") end
	function cr:arc(...) add("arc", ...) end
	function cr:close_path() add("close") end
	function cr:rectangle(...) add("rectangle", ...) end
	function cr:move_to(x, y) state.x, state.y = x, y end
	function cr:line_to(x, y) add("line", state.x, state.y, x, y) end
	function cr:text_path(text, font, size) add("text", text, state.x, state.y, font, size) end
end

--- Builds a context. A text of no character leaves nothing.
--- @param surface table|nil Its `drawn` receives the operations.
--- @return table cr
--- @return table drawn Array of { op, operator, colour, width?, path? }, or
---   { op = "text", text, x, y, font, size, colour, limit? }.
function M.new(surface)
	local cr, drawn = {}, {}
	local state = { operator = "OVER", path = {} }
	add_state(cr, state)
	--- Records one use of the path.
	local function record(op, keeps_path)
		drawn[#drawn + 1] = { op = op, operator = state.operator, colour = state.colour,
			width = op == "stroke" and state.width or nil, path = op ~= "paint" and state.path or nil }
		if not keeps_path then state.path = {} end
	end
	function cr:paint() record("paint", true) end
	function cr:fill() record("fill", false) end
	function cr:fill_preserve() record("fill", true) end
	function cr:stroke() record("stroke", false) end
	function cr:text(text, font, size, limit)
		if text == "" then return end
		drawn[#drawn + 1] = { op = "text", text = text, x = state.x, y = state.y, font = font, size = size,
			colour = state.colour, limit = limit }
	end
	if surface then surface.drawn = drawn end
	return cr, drawn
end

return M
