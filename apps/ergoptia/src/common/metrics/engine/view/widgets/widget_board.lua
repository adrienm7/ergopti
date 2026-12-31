--- common/metrics/engine/view/widgets/widget_board.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, The Ones That Were Put
--- DESCRIPTION:
--- The widgets the user put on the desktop and what was asked of each: added, changed,
--- moved, resized, removed, written to a file and read again. Written in the small
--- shared Lua: codegen-widgets.cjs turns it into AutoHotkey for Windows.
---
--- FEATURES & RATIONALE:
--- 1. A line of the file that says nothing readable is left out and the others are
---    kept: one damaged widget never takes the rest away.
--- 2. The file is text, one widget a line, so it can be copied to another computer; a
---    screen that does not exist there is the first one.
--- ==============================================================================

local Host = require("metrics.engine.view.widgets.widget_host")
local Catalogue = require("metrics.engine.view.widgets.widget_catalogue")
local Choices = require("metrics.engine.view.widgets.widget_choices")
local Drawing = require("metrics.engine.view.widgets.widget_drawing")
local Facts = require("metrics.engine.view.widgets.widget_facts")
local Places = require("metrics.engine.view.widgets.widget_places")
local Shapes = require("metrics.engine.view.widgets.widget_shapes")

local M = {}

local MARK = "ergopti-widgets"
local VERSION = "1"
local LINE_END = "\n"
local FIELD_END = "\t"
local FIELDS = 15
local PERCENT = 100
-- Ten units of a drawing are a logical pixel.
local UNITS = 10

--- All of them.
--- @class Board
--- @field widgets list<Widget>
--- @field hidden boolean
--- @field locked boolean Whether the mouse can no longer move them.
--- @field discreet boolean Whether they go while the screen is shared or presented.
--- @field last integer The last id given.

--- @return Board
function M.empty()
	local widgets = {} --- @type list<Widget>
	local board = { widgets = widgets, hidden = false, locked = false, discreet = true, last = 0 } --- @type Board
	return board
end

--- The widget of that id, or nil.
--- @param board Board
--- @param id integer
--- @return Widget?
function M.find(board, id)
	for _, widget in ipairs(board.widgets) do
		if widget.id == id then return widget end
	end
	return nil
end





-- =====================================
-- =====================================
-- ======= 1/ What Is Asked ============
-- =====================================
-- =====================================

--- Changes a choice that holds for all the widgets.
--- @param board Board
--- @param field string
--- @param value string
--- @return boolean Whether it is one.
function M.set_all(board, field, value)
	if not Choices.is_flag(value) then return false end
	local is_on = Choices.is_yes(value)
	if field == "hidden" then
		board.hidden = is_on
	elseif field == "locked" then
		board.locked = is_on
	elseif field == "discreet" then
		board.discreet = is_on
	else
		return false
	end
	return true
end

--- @param board Board
--- @param id integer
--- @return boolean Whether there was one.
function M.remove(board, id)
	for i = 1, #board.widgets do
		if Host.item(board.widgets, i).id == id then
			Host.remove(board.widgets, i)
			return true
		end
	end
	return false
end

--- The reads the widgets need.
--- @param board Board
--- @return list<Need>
function M.needs(board)
	local needs = {} --- @type list<Need>
	for _, widget in ipairs(board.widgets) do
		local kind = Choices.kind(widget.kind)
		if kind ~= nil then Facts.need(needs, kind.needs, widget.days) end
	end
	return needs
end

--- Whether one of them shows something: « live » the speed of the moment, « letters » the layout.
--- @param board Board
--- @param what string
--- @return boolean
function M.shows(board, what)
	for _, widget in ipairs(board.widgets) do
		local kind = Choices.kind(widget.kind)
		if kind ~= nil and kind.needs == what then return true end
	end
	return false
end

--- What to paint for a widget.
--- @param widget Widget
--- @param stats Stats
--- @param mirrored boolean
--- @return Drawing
function M.drawing(widget, stats, mirrored)
	local kind = Choices.kind(widget.kind)
	local form = "figure"
	local needs = "days"
	if kind ~= nil then
		form = kind.form
		needs = kind.needs
	end
	local ask = { form = form, metric = widget.metric, columns = widget.columns, rows = widget.rows, days = widget.days,
		goal = widget.goal, mirrored = mirrored } --- @type Ask
	return Drawing.draw(ask, Facts.facts(stats, needs, widget.days))
end

--- The colors of a widget. A ground that lets the wallpaper through takes those that read over any.
--- @param widget Widget
--- @param appearance string "light", "dark" or "contrast".
--- @return Palette
function M.colors(widget, appearance)
	return Catalogue.palette(appearance, widget.hue, M.ground(widget, appearance) < PERCENT)
end

--- How much of the ground shows, never under what its texts need, in percent.
--- @param widget Widget
--- @param appearance string
--- @return integer
function M.ground(widget, appearance)
	local least = Catalogue.least_opacity(appearance)
	if widget.opacity < least then return least end
	return widget.opacity
end





-- =====================================
-- =====================================
-- ======= 2/ On The Screens ===========
-- =====================================
-- =====================================

--- A length of a drawing on a screen, in the screen's points.
--- @param widget Widget
--- @param units integer
--- @param zoom integer The screen's, in percent.
--- @return integer
local function points(widget, units, zoom)
	return Host.divide(units * widget.scale * zoom, UNITS * PERCENT * PERCENT)
end

--- Where a widget stands.
--- @param widget Widget
--- @param screens list<Screen> At least one.
--- @return Area
function M.area(widget, screens)
	local zoom = Places.screen(screens, widget.place.screen).zoom
	return Places.standing(widget.place, points(widget, Shapes.length(widget.columns), zoom),
		points(widget, Shapes.length(widget.rows), zoom), screens)
end

--- Where the others stand on the same screen.
--- @param board Board
--- @param id integer
--- @param screen Screen
--- @param screens list<Screen>
--- @return list<Area>
local function others_on(board, id, screen, screens)
	local others = {} --- @type list<Area>
	for _, widget in ipairs(board.widgets) do
		if widget.id ~= id and Places.screen(screens, widget.place.screen).name == screen.name then
			Host.add(others, M.area(widget, screens))
		end
	end
	return others
end

--- Where a widget goes while the mouse moves it, drawn to the edges around.
--- @param board Board
--- @param widget Widget
--- @param x integer
--- @param y integer
--- @param screens list<Screen>
--- @return Area
function M.moving(board, widget, x, y, screens)
	local at = M.area(widget, screens)
	local screen = Places.holder(Places.area(x, y, at.w, at.h), screens)
	local gap = Host.divide(Catalogue.gap() * screen.zoom, PERCENT)
	local reach = Host.divide(Catalogue.reach() * screen.zoom, PERCENT)
	return Places.aligned(Places.area(x, y, at.w, at.h), others_on(board, widget.id, screen, screens), screen.area, reach, gap)
end

--- Keeps where a widget was dropped.
--- @param widget Widget
--- @param at Area
--- @param screens list<Screen>
function M.dropped(widget, at, screens)
	widget.place = Places.kept(at, screens)
end

--- Gives a widget the size its kind has that is the nearest to the one the mouse draws.
--- @param widget Widget
--- @param w integer In the screen's points.
--- @param h integer
--- @param screens list<Screen>
--- @return boolean Whether its size changed.
function M.stretched(widget, w, h, screens)
	local kind = Choices.kind(widget.kind)
	if kind == nil then return false end
	local zoom = Places.screen(screens, widget.place.screen).zoom
	local columns = widget.columns
	local rows = widget.rows
	local least = 0 - 1
	for _, size in ipairs(kind.sizes) do
		local dx = points(widget, Shapes.length(size.columns), zoom) - w
		local dy = points(widget, Shapes.length(size.rows), zoom) - h
		local away = dx * dx + dy * dy
		if least < 0 or away < least then
			least = away
			columns = size.columns
			rows = size.rows
		end
	end
	if columns == widget.columns and rows == widget.rows then return false end
	widget.columns = columns
	widget.rows = rows
	return true
end

--- Moves a widget one step, for the keyboard.
--- @param widget Widget
--- @param side string "left", "right", "up" or "down".
--- @param screens list<Screen>
--- @return boolean
function M.step(widget, side, screens)
	local at = M.area(widget, screens)
	local step = points(widget, Shapes.length(1), Places.screen(screens, widget.place.screen).zoom)
	step = Host.divide(step, 4)
	local x = at.x
	local y = at.y
	if side == "left" then
		x = x - step
	elseif side == "right" then
		x = x + step
	elseif side == "up" then
		y = y - step
	elseif side == "down" then
		y = y + step
	else
		return false
	end
	widget.place = Places.kept(Places.area(x, y, at.w, at.h), screens)
	return true
end

--- Puts a widget of a kind at the first free place.
--- @param board Board
--- @param kind_id string
--- @param screens list<Screen>
--- @return integer Its id, 0 when there is no such kind or no room for one more.
function M.add(board, kind_id, screens)
	local kind = Choices.kind(kind_id)
	if kind == nil or #board.widgets >= Catalogue.most() then return 0 end
	board.last = board.last + 1
	local widget = Choices.fresh(kind, board.last)
	local screen = Host.item(screens, 1)
	widget.place.screen = screen.name
	local at = M.area(widget, screens)
	local gap = Host.divide(Catalogue.gap() * screen.zoom, PERCENT)
	local step = Host.divide((Shapes.length(2) - Shapes.length(1)) * screen.zoom, UNITS * PERCENT)
	widget.place = Places.kept(Places.free(at.w, at.h, others_on(board, 0, screen, screens), screen.area, step, gap), screens)
	Host.add(board.widgets, widget)
	return widget.id
end





-- =====================================
-- =====================================
-- ======= 3/ In A File ================
-- =====================================
-- =====================================

--- @param board Board
--- @return string
function M.text(board)
	local lines = {} --- @type list<string>
	Host.add(lines, MARK .. FIELD_END .. VERSION .. FIELD_END .. Choices.flag(board.hidden) .. FIELD_END .. Choices.flag(board.locked)
		.. FIELD_END .. Choices.flag(board.discreet))
	for _, widget in ipairs(board.widgets) do
		local parts = {} --- @type list<string>
		Host.add(parts, widget.kind)
		Host.add(parts, widget.metric)
		Host.add(parts, Host.digits(widget.columns))
		Host.add(parts, Host.digits(widget.rows))
		Host.add(parts, Host.digits(widget.days))
		Host.add(parts, Host.digits(widget.goal))
		Host.add(parts, widget.hue)
		Host.add(parts, Host.digits(widget.scale))
		Host.add(parts, Host.digits(widget.opacity))
		Host.add(parts, Choices.flag(widget.above))
		-- A screen may have any name; one that would break the line is not looked for again.
		Host.add(parts, Host.join(Host.split(Host.join(Host.split(widget.place.screen, FIELD_END), " "), LINE_END), " "))
		Host.add(parts, Choices.flag(widget.place.right))
		Host.add(parts, Choices.flag(widget.place.low))
		Host.add(parts, Host.digits(widget.place.dx))
		Host.add(parts, Host.digits(widget.place.dy))
		Host.add(lines, Host.join(parts, FIELD_END))
	end
	return Host.join(lines, LINE_END) .. LINE_END
end

--- @param board Board
--- @param line string
local function read_widget(board, line)
	local parts = Host.split(line, FIELD_END)
	if #parts < FIELDS then return end
	local kind = Choices.kind(Host.item(parts, 1))
	if kind == nil or #board.widgets >= Catalogue.most() then return end
	board.last = board.last + 1
	local widget = Choices.fresh(kind, board.last)
	Choices.set(widget, "metric", Host.item(parts, 2))
	Choices.set(widget, "days", Host.item(parts, 5))
	Choices.set(widget, "goal", Host.item(parts, 6))
	Choices.set(widget, "hue", Host.item(parts, 7))
	Choices.set(widget, "scale", Host.item(parts, 8))
	Choices.set(widget, "opacity", Host.item(parts, 9))
	Choices.set(widget, "above", Host.item(parts, 10))
	Choices.resize(widget, Host.to_number(Host.item(parts, 3)), Host.to_number(Host.item(parts, 4)))
	local dx = Host.to_number(Host.item(parts, 14))
	local dy = Host.to_number(Host.item(parts, 15))
	if dx >= 0 and dy >= 0 then
		widget.place = { screen = Host.item(parts, 11), right = Choices.is_yes(Host.item(parts, 12)),
			low = Choices.is_yes(Host.item(parts, 13)), dx = dx, dy = dy } --- @type Place
	end
	Host.add(board.widgets, widget)
end

--- The name the widgets are kept under on every computer.
--- @return string
function M.kept_as()
	return "desktop_widgets"
end

--- What a file of widgets says; an empty desktop when it says nothing readable.
--- @param text string
--- @return Board
function M.read(text)
	local board = M.empty()
	local lines = Host.split(text, LINE_END)
	local first = Host.split(Host.item(lines, 1), FIELD_END)
	if #first < 5 then return board end
	if Host.item(first, 1) ~= MARK or Host.item(first, 2) ~= VERSION then return board end
	board.hidden = Choices.is_yes(Host.item(first, 3))
	board.locked = Choices.is_yes(Host.item(first, 4))
	board.discreet = Choices.is_yes(Host.item(first, 5))
	for i = 2, #lines do read_widget(board, Host.item(lines, i)) end
	return board
end

return M
