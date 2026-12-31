--- common/tests/lua/metrics/widget_surface_contract.lua

--- What the painters of the desktop widgets of macOS and Linux do alike: how a note is
--- made smaller, and what the mouse makes of a widget. Each system hands its painter
--- over a stand-in where a letter is half as wide as it is tall.
local M = {}

--- What the desk hands a painter for a widget of 200 on 100 logical pixels at 100, 50.
--- @param shapes table
--- @param more table|nil The fields that differ.
--- @return table spec
function M.spec_of(shapes, more)
	local spec = { drawing = { shapes = shapes, said = "Words: 12" }, area = { x = 100, y = 50, w = 200, h = 100 },
		colors = { ground = "#102030", ink = "#ffffff" }, ground = 80, zoom = 0.1, grip = 16, above = false, locked = false }
	for name, value in pairs(more or {}) do spec[name] = value end
	return spec
end

--- @param kind string
--- @param more table|nil The fields that differ.
--- @return table shape
function M.shape_of(kind, more)
	local shape = { kind = kind, color = "ink", x = 0, y = 0, w = 1000, h = 500, size = 100, text = "", align = "start",
		strong = false, points = {}, turn = 0, sweep = 0, foot = 0, least = 0, step = 5 }
	for name, value in pairs(more or {}) do shape[name] = value end
	return shape
end

--- A note is made smaller until its lines and its longest word fit, down to its least size.
--- @param helpers table
--- @param size_of function (shape) -> the size its letters are painted at.
--- @param unit number How large a painter says a size of 1 is.
function M.note(helpers, size_of, unit)
	local function size(text, w, h)
		return size_of(M.shape_of("note", { text = text, least = 40, w = w, h = h })) / unit
	end
	helpers.assert_eq(size("one two", 1000, 100), 100)
	helpers.assert_true(size("one two three four", 400, 150) < 100, "too many lines")
	helpers.assert_eq(size("statistics", 400, 1000), 80, "a word too wide")
	helpers.assert_eq(size(("a"):rep(99), 400, 100000), 40)
end

--- A widget follows the mouse: moved, dropped, resized by its corner.
--- @param helpers table
--- @param module table The painter.
--- @param mouse table { down(x, y), move(dx, dy), up() } over the widget shown, x and y from its corner,
---   dx and dy from where the button went down; moved_to() -> the x its window was last sent to.
function M.drag(helpers, module, mouse)
	local told = {}
	local function tell(name)
		return function(id, x, y)
			told[#told + 1] = ("%s %d %d %d"):format(name, id, x, y)
			-- The desk aligns it with another widget one pixel away.
			return { x = x + 1, y = y }
		end
	end
	module.listen({ moving = tell("moving"), dropped = tell("dropped"), stretched = tell("stretched") })
	module.show(7, M.spec_of({}))
	mouse.move(0, 0)
	mouse.down(5, 5)
	mouse.move(30, 10)
	helpers.assert_eq(mouse.moved_to(), 131)
	mouse.up()
	mouse.down(195, 95)
	mouse.move(40, 20)
	mouse.up()
	helpers.assert_eq(table.concat(told, ", "), "moving 7 130 60, dropped 7 130 60, stretched 7 240 120")
end

--- A right click opens the menu of the widget under it, and drags nothing.
--- @param helpers table
--- @param module table The painter.
--- @param mouse table { right(x, y), move(dx, dy), titles() -> the titles of the menu shown, choose(i) }
function M.menu(helpers, module, mouse)
	local told = {}
	module.listen({ moving = function() told[#told + 1] = "moving" end, menu = function(id)
		return { { title = "Settings " .. id, fn = function() told[#told + 1] = "settings" end }, { title = "-" },
			{ title = "Remove", fn = function() told[#told + 1] = "remove" end, disabled = true } }
	end })
	module.show(7, M.spec_of({}))
	mouse.right(5, 5)
	mouse.move(30, 10)
	helpers.assert_eq(table.concat(mouse.titles(), " | "), "Settings 7 | - | Remove")
	mouse.choose(1)
	helpers.assert_eq(table.concat(told, ", "), "settings")
end

return M
