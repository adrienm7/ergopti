--- common/metrics/engine/view/widgets/widget_charts.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Those That Tell Days
--- DESCRIPTION:
--- The widgets that show the days one by one: a figure and its week, a run, bars, a
--- curve, a calendar, the hours of the day. Written in the small shared Lua:
--- codegen-widgets.cjs turns it into AutoHotkey for Windows.
---
--- FEATURES & RATIONALE:
--- 1. A curve far from zero, such as a speed, is drawn near its lowest point, so that a
---    change shows; only a chart that starts from zero is filled.
--- ==============================================================================

local Host = require("metrics.engine.view.widgets.widget_host")
local Figures = require("metrics.engine.view.widgets.widget_figures")
local Shapes = require("metrics.engine.view.widgets.widget_shapes")
local Words = require("metrics.engine.view.widgets.widget_words")

local M = {}

local WEEK = 7
local HEAT_STEPS = 5
local NO_TEXT = ""





-- =====================================
-- =====================================
-- ======= 1/ Parts ====================
-- =====================================
-- =====================================

--- Bars side by side, the one marked in full color.
--- @param drawing Drawing
--- @param values list<integer>
--- @param x integer
--- @param y integer
--- @param w integer
--- @param h integer
--- @param marked integer The place of the one that stands out; 0 for all of them.
--- @param goal integer A bar that reaches it stands out too; 0 for no goal.
function M.paint_bars(drawing, values, x, y, w, h, marked, goal)
	local count = #values
	if count == 0 then return end
	local most = Figures.largest(values)
	if goal > most then most = goal end
	local step = Host.divide(w, count)
	local space = Host.divide(step, 4)
	local round = Host.divide(step - space, 3)
	if round > 40 then round = 40 end
	for i = 1, count do
		local value = Host.item(values, i)
		local left = x + (i - 1) * step
		local tall = 0
		if value > 0 and most > 0 then tall = Host.divide(value * h, most) end
		if tall < 16 then
			Shapes.box(drawing, left, y + h - 16, step - space, 16, "track", 8)
		else
			local color = "soft"
			if marked == 0 or i == marked or (goal > 0 and value >= goal) then color = "series" end
			local rounding = round
			if tall < rounding + rounding then rounding = Host.divide(tall, 2) end
			Shapes.box(drawing, left, y + h - tall, step - space, tall, color, rounding)
		end
	end
	if goal > 0 and most > 0 then
		Shapes.box(drawing, x, y + h - Host.divide(goal * h, most), w - space, 10, "muted", 5)
	end
end

--- The initial of each of the last seven days, today the last and in full ink.
--- @param drawing Drawing
--- @param facts Facts
--- @param x integer
--- @param y integer
--- @param step integer
--- @param w integer
local function week_days(drawing, facts, x, y, step, w)
	for i = 1, WEEK do
		local day = facts.weekday + i
		if day > WEEK then day = day - WEEK end
		local color = "muted"
		if i == WEEK then color = "ink" end
		Shapes.write(drawing, x + (i - 1) * step, y, w, drawing.small, color, Host.text("widgets.weekday." .. Host.digits(day)), "center",
			i == WEEK)
	end
end

--- The last seven days as dots, full on those that reached the goal.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
--- @param x integer
--- @param w integer
--- @param bottom integer Where they end.
--- @param part integer What a dot takes of its share of the width, in percent.
--- @param named boolean Whether the initial of each day is under it.
function M.week_dots(drawing, ask, facts, x, w, bottom, part, named)
	local step = Host.divide(w, WEEK)
	local dot = Host.divide(step * part, 100)
	local y = bottom - dot
	if named then
		y = y - drawing.small - 40
		week_days(drawing, facts, x, y + dot + 40, step, dot)
	end
	local values = Figures.series(facts.days, WEEK, ask.metric)
	for i = 1, WEEK do
		local color = "track"
		if Host.item(values, i) >= ask.goal then color = "vivid" end
		Shapes.box(drawing, x + (i - 1) * step, y, dot, dot, color, Host.divide(dot, 2))
	end
end

--- One figure in one cell: a short text or none, the figure, its name on two lines.
--- @param drawing Drawing
--- @param above string
--- @param figure string
--- @param name string
function M.in_one_cell(drawing, above, figure, name)
	local room = drawing.room
	Shapes.write(drawing, drawing.pad, drawing.pad - 20, room, drawing.small, "muted", above, "start", false)
	local top = drawing.pad + 135
	local tall = 240
	if above == NO_TEXT then
		top = drawing.pad - 20
		tall = 360
	end
	Shapes.write(drawing, drawing.pad, top, room, tall, "ink", figure, "start", true)
	Shapes.note(drawing, drawing.pad, drawing.pad + 405, room, drawing.h - drawing.pad - drawing.pad - 345, "muted", name)
end

--- The smallest number of a list that is a figure.
--- @param values list<integer>
--- @return integer
local function smallest(values)
	local least = Figures.largest(values)
	for _, value in ipairs(values) do
		if value >= 0 and value < least then least = value end
	end
	return least
end

--- A curve through the figures that exist. The ground under it is filled when the curve starts from zero only: figures
--- far from it, such as a speed, are drawn near one another so that a change shows.
--- @param drawing Drawing
--- @param values list<integer>
--- @param x integer
--- @param y integer
--- @param w integer
--- @param h integer
function M.paint_curve(drawing, values, x, y, w, h)
	local most = Figures.largest(values)
	if most == 0 then
		Shapes.box(drawing, x, y + h - 10, w, 10, "track", 5)
		return
	end
	local floor = smallest(values)
	floor = floor - Host.divide(most - floor, 3)
	if floor < 0 then floor = 0 end
	local line = Shapes.shape("line", x, y, w, h, "vivid", 28)
	local area = Shapes.shape("area", x, y, w, h, "wash", 0)
	local last = 0
	local span = #values - 1
	if span < 1 then span = 1 end
	local height = most - floor
	if height == 0 then height = 1 end
	for i = 1, #values do
		local value = Host.item(values, i)
		if value >= 0 then
			local at = x + Host.divide((i - 1) * w, span)
			local up = y + h - Host.divide((value - floor) * h, height)
			if #line.points == 0 then
				Host.add(area.points, at)
				Host.add(area.points, y + h)
			end
			Host.add(line.points, at)
			Host.add(line.points, up)
			Host.add(area.points, at)
			Host.add(area.points, up)
			last = at
		end
	end
	Host.add(area.points, last)
	Host.add(area.points, y + h)
	local count = #line.points
	if count > 2 then
		if floor == 0 then Host.add(drawing.shapes, area) end
		Host.add(drawing.shapes, line)
	end
	Shapes.box(drawing, x, y + h, w, 10, "track", 5)
	Shapes.box(drawing, last - 45, Host.item(line.points, count) - 45, 90, 90, "vivid", 45)
end




-- =====================================
-- =====================================
-- ======= 2/ Forms ====================
-- =====================================
-- =====================================


--- One figure, large; the days that led to it when there is room.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.figure(drawing, ask, facts)
	local value = Figures.value(Figures.sum(facts.days, ask.days - 1, 0), ask.metric)
	drawing.said = Words.said_figure(ask.metric, ask.days, value)
	if ask.columns == 1 then
		M.in_one_cell(drawing, Host.text("widgets.short_period." .. Host.digits(ask.days)), Words.written(ask.metric, value), Words.name(ask.metric))
		return
	end
	local room = drawing.room
	local tall = 300
	if ask.rows > 1 then tall = 440 end
	Shapes.head(drawing, Words.name(ask.metric), NO_TEXT)
	local top = drawing.top
	Shapes.write(drawing, drawing.pad, top, room, tall, "ink", Words.written(ask.metric, value), "start", true)
	local below = top + tall + 35
	local half = Host.divide(room * 2, 3)
	Shapes.write(drawing, drawing.pad, below, half, drawing.small, "muted", Words.period(ask.days), "start", false)
	Shapes.write(drawing, drawing.pad + half, below, room - half, drawing.small, "muted", Words.moved(Figures.change(facts.days, ask.days, ask.metric)),
		"end", false)
	if ask.rows == 1 then return end
	local y = below + drawing.small + 100
	M.paint_bars(drawing, Figures.series(facts.days, WEEK, ask.metric), drawing.pad, y, room, drawing.h - drawing.pad - y, WEEK, 0)
end

--- How many days in a row reached the goal, and the days of the week.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.run(drawing, ask, facts)
	local count = Figures.run(facts.days, ask.metric, ask.goal)
	local longest = Figures.longest_run(facts.days, ask.metric, ask.goal)
	local room = drawing.room
	local text = Words.run_days(count)
	local best = Words.fill(Host.text("widgets.run_longest"), "n", Words.grouped(longest))
	if ask.columns == 1 then
		drawing.said = Words.said_list(Host.text("widgets.run"), text)
		M.in_one_cell(drawing, NO_TEXT, Words.grouped(count), Host.text("widgets.run"))
		return
	end
	Shapes.head(drawing, Host.text("widgets.run"), NO_TEXT)
	local tall = 250
	if ask.rows > 1 then tall = 380 end
	local top = drawing.top
	Shapes.write(drawing, drawing.pad, top, room, tall, "ink", text, "start", true)
	drawing.said = Words.said_list(Host.text("widgets.run"), text) .. " " .. best .. "."
	if ask.rows == 1 and ask.columns > 2 then
		local half = Host.divide(room, 2)
		Shapes.write(drawing, drawing.pad, top + tall + 40, half, drawing.small, "muted", best, "start", false)
		M.week_dots(drawing, ask, facts, drawing.pad + half, half, drawing.h - drawing.pad, 75, true)
		return
	end
	if ask.rows > 1 then
		Shapes.write(drawing, drawing.pad, top + tall + 40, room, drawing.small, "muted", best, "start", false)
		M.week_dots(drawing, ask, facts, drawing.pad, room, drawing.h - drawing.pad, 75, true)
	else
		M.week_dots(drawing, ask, facts, drawing.pad, room, drawing.h - drawing.pad + 20, 50, false)
	end
end

--- The figure of the period and what is said beside it, above a chart.
--- @param drawing Drawing
--- @param ask Ask
--- @param value integer
--- @param aside string
--- @return integer Where the chart begins.
local function chart_head(drawing, ask, value, aside)
	local room = drawing.room
	local y = drawing.top
	local tall = 240
	if ask.columns > 2 then
		Shapes.head(drawing, Words.name(ask.metric), Words.period(ask.days))
		local half = Host.divide(room, 2)
		Shapes.write(drawing, drawing.pad, y, half, tall, "ink", Words.written(ask.metric, value), "start", true)
		Shapes.write(drawing, drawing.pad + half, y + tall - drawing.small - 20, room - half, drawing.small, "muted", aside, "end", false)
		return y + tall + 90
	end
	Shapes.head(drawing, Words.name(ask.metric), NO_TEXT)
	Shapes.write(drawing, drawing.pad, y, room, tall, "ink", Words.written(ask.metric, value), "start", true)
	Shapes.write(drawing, drawing.pad, y + tall + 20, room, drawing.small, "muted", Words.period(ask.days), "start", false)
	return y + tall + drawing.small + 100
end

--- The last days as bars, with the goal across them.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.bars(drawing, ask, facts)
	local values = Figures.series(facts.days, ask.days, ask.metric)
	local value = Figures.value(Figures.sum(facts.days, ask.days - 1, 0), ask.metric)
	local best = Words.fill(Host.text("widgets.best_day"), "value", Words.written(ask.metric, Figures.largest(values)))
	local room = drawing.room
	local y = chart_head(drawing, ask, value, best)
	local bottom = drawing.h - drawing.pad
	if ask.days == WEEK then
		bottom = bottom - drawing.small - 30
		local step = Host.divide(room, WEEK)
		week_days(drawing, facts, drawing.pad, bottom + 50, step, step - Host.divide(step, 4))
	end
	M.paint_bars(drawing, values, drawing.pad, y, room, bottom - y, #values, ask.goal)
	drawing.said = Words.said_figure(ask.metric, ask.days, value) .. " " .. best .. "."
end

--- The figure day after day, as a curve.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.curve(drawing, ask, facts)
	local values = Figures.series(facts.days, ask.days, ask.metric)
	local value = Figures.value(Figures.sum(facts.days, ask.days - 1, 0), ask.metric)
	local y = chart_head(drawing, ask, value, Words.moved(Figures.change(facts.days, ask.days, ask.metric)))
	M.paint_curve(drawing, values, drawing.pad + 45, y, drawing.room - 90, drawing.h - drawing.pad - 10 - y)
	drawing.said = Words.said_figure(ask.metric, ask.days, value) .. " "
		.. Words.fill(Host.text("widgets.best_day"), "value", Words.written(ask.metric, Figures.largest(values))) .. "."
end

--- One square a day, week after week, darker when more was typed.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.calendar(drawing, ask, facts)
	Shapes.head(drawing, Words.name(ask.metric), NO_TEXT)
	local top = drawing.top + 60
	local step = Host.divide(drawing.h - drawing.pad - top, WEEK)
	local space = Host.divide(step, 6)
	local weeks = Host.divide(drawing.room + space, step)
	local count = (weeks - 1) * WEEK + facts.weekday
	local values = Figures.series(facts.days, count, ask.metric)
	local most = Figures.largest(values)
	local active = 0
	local left = drawing.pad + Host.divide(drawing.room + space - weeks * step, 2)
	for i = 1, count do
		local value = Host.item(values, i)
		local column = Host.divide(i - 1, WEEK)
		local color = "track"
		if value > 0 and most > 0 then
			active = active + 1
			color = "heat" .. Host.digits(1 + Host.divide((value - 1) * HEAT_STEPS, most))
		end
		Shapes.box(drawing, left + column * step, top + (i - 1 - column * WEEK) * step, step - space, step - space, color,
			Host.divide(step, 5))
	end
	local said = {} --- @type list<string>
	Host.add(said, "name")
	Host.add(said, Words.name(ask.metric))
	Host.add(said, "weeks")
	Host.add(said, Host.digits(weeks))
	Host.add(said, "days")
	Host.add(said, Host.digits(active))
	Host.add(said, "best")
	Host.add(said, Words.written(ask.metric, most))
	drawing.said = Host.fill(Host.text("widgets.said_calendar"), said)
end

--- « 14 h » of the interface.
--- @param hour integer
--- @return string
local function hour_text(hour)
	return Words.fill(Host.text("widgets.hour"), "h", Host.digits(hour))
end

--- The hours of the day somebody types the most.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.hours(drawing, ask, facts)
	local period = NO_TEXT
	if ask.columns > 2 then period = Words.period(ask.days) end
	Shapes.head(drawing, Host.text("widgets.hours_title"), period)
	local room = drawing.room
	local best = Figures.place_of_largest(facts.hours)
	local y = drawing.top + 70
	local bottom = drawing.h - drawing.pad - drawing.small - 60
	M.paint_bars(drawing, facts.hours, drawing.pad, y, room, bottom - y, best, 0)
	local quarter = Host.divide(room, 4)
	for i = 0, 3 do
		Shapes.write(drawing, drawing.pad + i * quarter, bottom + 60, quarter, drawing.small, "muted", hour_text(i * 6), "start", false)
	end
	if best == 0 then
		drawing.said = Words.said_list(Host.text("widgets.hours_title"), Host.text("widgets.nothing_yet"))
	else
		drawing.said = Words.fill(Host.text("widgets.said_hours"), "hour", hour_text(best - 1))
	end
end

return M
