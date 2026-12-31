--- common/metrics/engine/view/widgets/widget_places.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Their Places
--- DESCRIPTION:
--- Where a widget stands: kept from the nearest corner of its screen, aligned with the
--- edges and with the other widgets when it is moved, and found again after a screen
--- was unplugged or changed its size. Written in the small shared Lua:
--- codegen-widgets.cjs turns it into AutoHotkey for Windows.
---
--- FEATURES & RATIONALE:
--- 1. A place is a screen, a corner and two distances, so a screen that grows, shrinks
---    or changes its scale keeps the widget at the same corner.
--- 2. A widget whose screen is gone stands on the first one, and its place is not
---    written again: it goes back when the screen does.
--- 3. Lengths are those of the screen the system gives; nothing is written here in a
---    unit of its own.
--- ==============================================================================

local Host = require("metrics.engine.view.widgets.widget_host")

local M = {}

local PERCENT = 100

--- @class Area
--- @field x integer
--- @field y integer
--- @field w integer
--- @field h integer

--- A screen, without its menu bar, its Dock or its taskbar.
--- @class Screen
--- @field name string What the system calls it, the same after a restart.
--- @field area Area
--- @field zoom integer How many of its points a logical pixel takes, in percent.

--- Where a widget was put.
--- @class Place
--- @field screen string
--- @field right boolean Counted from the right edge.
--- @field low boolean Counted from the bottom edge.
--- @field dx integer In logical pixels, as dy.
--- @field dy integer

--- @param x integer
--- @param y integer
--- @param w integer
--- @param h integer
--- @return Area
function M.area(x, y, w, h)
	local made = { x = x, y = y, w = w, h = h } --- @type Area
	return made
end

--- @param value integer
--- @param least integer
--- @param most integer
--- @return integer
local function between(value, least, most)
	if value > most then value = most end
	if value < least then value = least end
	return value
end

--- The screen of that name, or the first one.
--- @param screens list<Screen>
--- @param name string
--- @return Screen
function M.screen(screens, name)
	for _, screen in ipairs(screens) do
		if screen.name == name then return screen end
	end
	return Host.item(screens, 1)
end

--- An area moved so that all of it is on the screen.
--- @param at Area
--- @param within Area
--- @return Area
function M.inside(at, within)
	return M.area(between(at.x, within.x, within.x + within.w - at.w), between(at.y, within.y, within.y + within.h - at.h),
		at.w, at.h)
end

--- Where a widget of that size stands.
--- @param place Place
--- @param w integer
--- @param h integer
--- @param screens list<Screen> At least one.
--- @return Area
function M.standing(place, w, h, screens)
	local screen = M.screen(screens, place.screen)
	local on = screen.area
	local dx = Host.divide(place.dx * screen.zoom, PERCENT)
	local dy = Host.divide(place.dy * screen.zoom, PERCENT)
	local x = on.x + dx
	local y = on.y + dy
	if place.right then x = on.x + on.w - w - dx end
	if place.low then y = on.y + on.h - h - dy end
	return M.inside(M.area(x, y, w, h), on)
end

--- The screen that holds the middle of an area, or the first one.
--- @param at Area
--- @param screens list<Screen>
--- @return Screen
function M.holder(at, screens)
	local x = at.x + Host.divide(at.w, 2)
	local y = at.y + Host.divide(at.h, 2)
	for _, screen in ipairs(screens) do
		local on = screen.area
		if x >= on.x and x < on.x + on.w and y >= on.y and y < on.y + on.h then return screen end
	end
	return Host.item(screens, 1)
end

--- What to keep of where a widget was dropped.
--- @param at Area
--- @param screens list<Screen>
--- @return Place
function M.kept(at, screens)
	local screen = M.holder(at, screens)
	local on = screen.area
	local put = M.inside(at, on)
	local left = put.x - on.x
	local top = put.y - on.y
	local from_right = on.w - put.w - left
	local from_bottom = on.h - put.h - top
	local made = { screen = screen.name, right = from_right < left, low = from_bottom < top, dx = left, dy = top } --- @type Place
	if made.right then made.dx = from_right end
	if made.low then made.dy = from_bottom end
	made.dx = Host.divide(made.dx * PERCENT + screen.zoom - 1, screen.zoom)
	made.dy = Host.divide(made.dy * PERCENT + screen.zoom - 1, screen.zoom)
	return made
end

--- The nearest of some lines to a value, or the value when none is within reach.
--- @param value integer
--- @param lines list<integer>
--- @param reach integer
--- @return integer
local function nearest(value, lines, reach)
	local best = value
	local least = reach + 1
	for _, line in ipairs(lines) do
		local away = line - value
		if away < 0 then away = 0 - away end
		if away < least then
			least = away
			best = line
		end
	end
	return best
end

--- A widget being moved, drawn to the edges of the screen and of the other widgets.
--- @param at Area
--- @param others list<Area>
--- @param on Area The screen under it.
--- @param reach integer How near an edge must be.
--- @param gap integer The space kept between two widgets.
--- @return Area
function M.aligned(at, others, on, reach, gap)
	local across = {} --- @type list<integer>
	local down = {} --- @type list<integer>
	Host.add(across, on.x + gap)
	Host.add(across, on.x + on.w - at.w - gap)
	Host.add(down, on.y + gap)
	Host.add(down, on.y + on.h - at.h - gap)
	for _, other in ipairs(others) do
		Host.add(across, other.x)
		Host.add(across, other.x + other.w - at.w)
		Host.add(across, other.x + other.w + gap)
		Host.add(across, other.x - at.w - gap)
		Host.add(down, other.y)
		Host.add(down, other.y + other.h - at.h)
		Host.add(down, other.y + other.h + gap)
		Host.add(down, other.y - at.h - gap)
	end
	return M.inside(M.area(nearest(at.x, across, reach), nearest(at.y, down, reach), at.w, at.h), on)
end

--- Whether two areas touch, the space between two widgets counted.
--- @param a Area
--- @param b Area
--- @param gap integer
--- @return boolean
local function touch(a, b, gap)
	return a.x < b.x + b.w + gap and b.x < a.x + a.w + gap and a.y < b.y + b.h + gap and b.y < a.y + a.h + gap
end

--- The first free place for a new widget: down from the top right corner, then the next column.
--- @param w integer
--- @param h integer
--- @param others list<Area>
--- @param on Area
--- @param step integer A cell and its space.
--- @param gap integer
--- @return Area
function M.free(w, h, others, on, step, gap)
	local x = on.x + on.w - w - gap
	while x >= on.x + gap do
		local y = on.y + gap
		while y + h + gap <= on.y + on.h do
			local at = M.area(x, y, w, h)
			local is_free = true
			for _, other in ipairs(others) do
				if touch(at, other, gap) then is_free = false end
			end
			if is_free then return at end
			y = y + step
		end
		x = x - step
	end
	return M.inside(M.area(on.x + on.w - w - gap, on.y + gap, w, h), on)
end

return M
