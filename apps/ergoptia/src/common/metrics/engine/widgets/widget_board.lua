--- common/metrics/engine/widgets/widget_board.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, The Ones That Were Put
--- DESCRIPTION:
--- The widgets the user put on the desktop and what was asked of each: added, changed,
--- moved, resized, removed, written to a file and read again. Written in the small
--- shared Lua: codegen-widgets.cjs turns it into AutoHotkey for Windows.
---
--- FEATURES & RATIONALE:
--- 1. A choice is taken only when the catalogue offers it, wherever it comes from: the
---    page, the file, a mouse.
--- 2. A line of the file that says nothing readable is left out and the others are
---    kept: one damaged widget never takes the rest away.
--- 3. The file is text, one widget a line, so it can be copied to another computer; a
---    screen that does not exist there is the first one.
--- ==============================================================================

local Host = require("metrics.engine.widgets.widget_host")
local Catalogue = require("metrics.engine.widgets.widget_catalogue")
local Drawing = require("metrics.engine.widgets.widget_drawing")
local Facts = require("metrics.engine.widgets.widget_facts")
local Places = require("metrics.engine.widgets.widget_places")

local M = {}

local MARK = "ergopti-widgets"
local VERSION = "1"
local LINE_END = "\n"
local FIELD_END = "\t"
local FIELDS = 15
local YES = "1"
local NO = "0"
local PERCENT = 100
-- Ten units of a drawing are a logical pixel.
local UNITS = 10

--- A widget of the desktop.
--- @class Widget
--- @field id integer
--- @field kind string
--- @field metric string
--- @field columns integer
--- @field rows integer
--- @field days integer
--- @field goal integer
--- @field hue string
--- @field scale integer In percent.
--- @field opacity integer Of its ground, in percent.
--- @field above boolean Over the other windows instead of under them.
--- @field place Place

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

--- @param numbers list<integer>
--- @param value integer
--- @return boolean
local function has_number(numbers, value)
	for _, known in ipairs(numbers) do
		if known == value then return true end
	end
	return false
end

--- @param texts list<string>
--- @param value string
--- @return boolean
local function has_text(texts, value)
	for _, known in ipairs(texts) do
		if known == value then return true end
	end
	return false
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

--- The kind of that id, or nil.
--- @param id string
--- @return Kind?
function M.kind(id)
	for _, kind in ipairs(Catalogue.kinds()) do
		if kind.id == id then return kind end
	end
	return nil
end

--- Whether a kind comes in a size.
--- @param kind Kind
--- @param columns integer
--- @param rows integer
--- @return boolean
local function has_size(kind, columns, rows)
	for _, size in ipairs(kind.sizes) do
		if size.columns == columns and size.rows == rows then return true end
	end
	return false
end

--- A widget as the catalogue gives it.
--- @param kind Kind
--- @param id integer
--- @return Widget
function M.fresh(kind, id)
	local size = Host.item(kind.sizes, 1)
	local metric = Host.item(kind.metrics, 1)
	local place = { screen = "", right = true, low = false, dx = Catalogue.gap(), dy = Catalogue.gap() } --- @type Place
	local widget = { id = id, kind = kind.id, metric = metric, columns = size.columns, rows = size.rows, days = kind.days,
		goal = Catalogue.goal(metric), hue = kind.hue, scale = PERCENT, opacity = PERCENT, above = false, place = place } --- @type Widget
	return widget
end





-- =====================================
-- =====================================
-- ======= 1/ What Is Asked ============
-- =====================================
-- =====================================

--- Changes one choice of a widget; one the catalogue does not offer leaves it as it is.
--- @param widget Widget
--- @param field string
--- @param value string
--- @return boolean Whether the catalogue offers it.
function M.set(widget, field, value)
	local kind = M.kind(widget.kind)
	if kind == nil then return false end
	local amount = Host.to_number(value)
	if field == "metric" and has_text(kind.metrics, value) then
		widget.metric = value
		widget.goal = Catalogue.goal(value)
		return true
	end
	if field == "size" then
		for _, size in ipairs(kind.sizes) do
			if Host.digits(size.columns) .. "x" .. Host.digits(size.rows) == value then
				widget.columns = size.columns
				widget.rows = size.rows
				return true
			end
		end
		return false
	end
	if field == "days" and has_number(Catalogue.periods(), amount) then
		widget.days = amount
		return true
	end
	if field == "goal" and has_number(Catalogue.goals(widget.metric), amount) then
		widget.goal = amount
		return true
	end
	if field == "hue" and has_text(Catalogue.hues(), value) then
		widget.hue = value
		return true
	end
	if field == "scale" and has_number(Catalogue.scales(), amount) then
		widget.scale = amount
		return true
	end
	if field == "opacity" and has_number(Catalogue.opacities(), amount) then
		widget.opacity = amount
		return true
	end
	if field == "above" and (value == YES or value == NO) then
		widget.above = value == YES
		return true
	end
	return false
end

--- Changes a choice that holds for all the widgets.
--- @param board Board
--- @param field string
--- @param value string
--- @return boolean Whether it is one.
function M.set_all(board, field, value)
	if value ~= YES and value ~= NO then return false end
	local is_on = value == YES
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
		local kind = M.kind(widget.kind)
		if kind ~= nil then Facts.need(needs, kind.needs, widget.days) end
	end
	return needs
end

--- Whether one of them shows the speed of the moment.
--- @param board Board
--- @return boolean
function M.is_live(board)
	for _, widget in ipairs(board.widgets) do
		local kind = M.kind(widget.kind)
		if kind ~= nil and kind.needs == "live" then return true end
	end
	return false
end

--- What to paint for a widget.
--- @param widget Widget
--- @param stats Stats
--- @param mirrored boolean
--- @return Drawing
function M.drawing(widget, stats, mirrored)
	local kind = M.kind(widget.kind)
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
	return Places.standing(widget.place, points(widget, Drawing.length(widget.columns), zoom),
		points(widget, Drawing.length(widget.rows), zoom), screens)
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
	local kind = M.kind(widget.kind)
	if kind == nil then return false end
	local zoom = Places.screen(screens, widget.place.screen).zoom
	local columns = widget.columns
	local rows = widget.rows
	local least = 0 - 1
	for _, size in ipairs(kind.sizes) do
		local dx = points(widget, Drawing.length(size.columns), zoom) - w
		local dy = points(widget, Drawing.length(size.rows), zoom) - h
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
	local step = points(widget, Drawing.length(1), Places.screen(screens, widget.place.screen).zoom)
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
	local kind = M.kind(kind_id)
	if kind == nil or #board.widgets >= Catalogue.most() then return 0 end
	board.last = board.last + 1
	local widget = M.fresh(kind, board.last)
	local screen = Host.item(screens, 1)
	widget.place.screen = screen.name
	local at = M.area(widget, screens)
	local gap = Host.divide(Catalogue.gap() * screen.zoom, PERCENT)
	local step = Host.divide((Drawing.length(2) - Drawing.length(1)) * screen.zoom, UNITS * PERCENT)
	widget.place = Places.kept(Places.free(at.w, at.h, others_on(board, 0, screen, screens), screen.area, step, gap), screens)
	Host.add(board.widgets, widget)
	return widget.id
end





-- =====================================
-- =====================================
-- ======= 3/ In A File ================
-- =====================================
-- =====================================

--- @param value boolean
--- @return string
local function flag(value)
	if value then return YES end
	return NO
end

--- @param board Board
--- @return string
function M.text(board)
	local lines = {} --- @type list<string>
	Host.add(lines, MARK .. FIELD_END .. VERSION .. FIELD_END .. flag(board.hidden) .. FIELD_END .. flag(board.locked)
		.. FIELD_END .. flag(board.discreet))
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
		Host.add(parts, flag(widget.above))
		-- A screen may have any name; one that would break the line is not looked for again.
		Host.add(parts, Host.join(Host.split(Host.join(Host.split(widget.place.screen, FIELD_END), " "), LINE_END), " "))
		Host.add(parts, flag(widget.place.right))
		Host.add(parts, flag(widget.place.low))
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
	local kind = M.kind(Host.item(parts, 1))
	if kind == nil or #board.widgets >= Catalogue.most() then return end
	board.last = board.last + 1
	local widget = M.fresh(kind, board.last)
	M.set(widget, "metric", Host.item(parts, 2))
	M.set(widget, "days", Host.item(parts, 5))
	M.set(widget, "goal", Host.item(parts, 6))
	M.set(widget, "hue", Host.item(parts, 7))
	M.set(widget, "scale", Host.item(parts, 8))
	M.set(widget, "opacity", Host.item(parts, 9))
	M.set(widget, "above", Host.item(parts, 10))
	local columns = Host.to_number(Host.item(parts, 3))
	local rows = Host.to_number(Host.item(parts, 4))
	if has_size(kind, columns, rows) then
		widget.columns = columns
		widget.rows = rows
	end
	local dx = Host.to_number(Host.item(parts, 14))
	local dy = Host.to_number(Host.item(parts, 15))
	if dx >= 0 and dy >= 0 then
		widget.place = { screen = Host.item(parts, 11), right = Host.item(parts, 12) == YES,
			low = Host.item(parts, 13) == YES, dx = dx, dy = dy } --- @type Place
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
	board.hidden = Host.item(first, 3) == YES
	board.locked = Host.item(first, 4) == YES
	board.discreet = Host.item(first, 5) == YES
	for i = 2, #lines do read_widget(board, Host.item(lines, i)) end
	return board
end

return M
