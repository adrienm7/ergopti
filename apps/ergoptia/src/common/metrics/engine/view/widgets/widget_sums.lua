--- common/metrics/engine/view/widgets/widget_sums.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Those That Sum Up
--- DESCRIPTION:
--- The widgets that put figures side by side: the best day, the keys kept, where what
--- was not typed came from, a period and the one before, the days of the week, and all
--- of today at once. Written in the small shared Lua: codegen-widgets.cjs turns it into
--- AutoHotkey for Windows.
---
--- FEATURES & RATIONALE:
--- 1. Two parts of one bar are never told by their color alone: each has its name and
---    its figure.
--- 2. The figures of the same day are the same as in the other widgets: all come from
---    widget_figures.lua.
--- ==============================================================================

local Host = require("metrics.engine.view.widgets.widget_host")
local Figures = require("metrics.engine.view.widgets.widget_figures")
local Shapes = require("metrics.engine.view.widgets.widget_shapes")
local Words = require("metrics.engine.view.widgets.widget_words")
local Charts = require("metrics.engine.view.widgets.widget_charts")

local M = {}

local FULL_TURN = 360
local WEEK = 7
local MONTH = 30
local WHOLE = 100
local NO_TEXT = ""





-- =====================================
-- =====================================
-- ======= 1/ One Figure ===============
-- =====================================
-- =====================================

--- « 12 days ago », « Today ».
--- @param back integer
--- @return string
local function ago(back)
	if back == 0 then return Words.period(1) end
	if back == 1 then return Host.text("widgets.yesterday") end
	return Words.fill(Host.text("widgets.ago"), "n", Words.grouped(back))
end

--- The best day of a figure, and how long ago it was.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.best(drawing, ask, facts)
	local values = Figures.candidates(facts.days, ask.days, ask.metric)
	local place = Figures.place_of_largest(values)
	local figure = Words.written(ask.metric, Figures.none())
	local since = Host.text("widgets.nothing_yet")
	if place > 0 then
		figure = Words.written(ask.metric, Host.item(values, place))
		since = ago(#values - place)
	end
	local name = Words.name(ask.metric)
	drawing.said = Words.said_list(Host.text("widgets.best"), name .. " " .. figure .. ", " .. since)
	if ask.columns == 1 then
		Charts.in_one_cell(drawing, Host.text("widgets.best"), figure, name)
		return
	end
	local room = drawing.room
	Shapes.head(drawing, Host.text("widgets.best"), NO_TEXT)
	if ask.rows == 1 then
		local half = Host.divide(room, 2)
		Shapes.write(drawing, drawing.pad, drawing.top, room, 300, "ink", figure, "start", true)
		Shapes.write(drawing, drawing.pad, drawing.top + 335, half, drawing.small, "muted", name, "start", false)
		Shapes.write(drawing, drawing.pad + half, drawing.top + 335, room - half, drawing.small, "muted", since, "end", false)
		return
	end
	Shapes.write(drawing, drawing.pad, drawing.top + 120, room, 560, "ink", figure, "start", true)
	Shapes.write(drawing, drawing.pad, drawing.top + 760, room, drawing.title, "ink", name, "start", false)
	Shapes.box(drawing, drawing.pad, drawing.h - drawing.pad - drawing.small - 110, room, 36, "vivid", 18)
	Shapes.write(drawing, drawing.pad, drawing.h - drawing.pad - drawing.small, room, drawing.small, "muted", since, "start", false)
end

--- A part of a hundred, as a ring.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.share(drawing, ask, facts)
	local value = Figures.value(Figures.sum(facts.days, ask.days - 1, 0), ask.metric)
	local name = Words.name(ask.metric)
	drawing.said = Words.said_figure(ask.metric, ask.days, value)
	local across = drawing.h - drawing.pad - drawing.pad
	local thick = Host.divide(across, 9)
	Shapes.ring(drawing, drawing.pad, drawing.pad, across, "track", thick, 0, FULL_TURN)
	if value > 0 then
		Shapes.ring(drawing, drawing.pad, drawing.pad, across, "vivid", thick, 0, Host.divide(value * FULL_TURN, WHOLE))
	end
	local figure = Words.written(ask.metric, value)
	local inside = Host.divide(across * 3, 5)
	local left = drawing.pad + Host.divide(across - inside, 2)
	local tall = Host.divide(across, 5)
	if ask.columns == 1 then tall = Host.divide(across, 3) end
	local top = drawing.pad + Host.divide(across - tall, 2)
	if ask.columns == 2 then
		Shapes.write(drawing, left, top - 60, inside, tall, "ink", figure, "center", true)
		Shapes.write(drawing, left, top + tall, inside, drawing.small, "muted", name, "center", false)
		return
	end
	Shapes.write(drawing, left, top, inside, tall, "ink", figure, "center", true)
	if ask.columns == 1 then return end
	local x = drawing.pad + across + drawing.pad
	local room = drawing.w - x - drawing.pad
	local y = drawing.pad + 40
	Shapes.write(drawing, x, y, room, drawing.title, "muted", name, "start", true)
	Shapes.write(drawing, x, y + 190, room, drawing.small, "muted", Words.period(ask.days), "start", false)
	y = y + 460
	Charts.paint_bars(drawing, Figures.series(facts.days, WEEK, ask.metric), x, y, room, drawing.h - drawing.pad - y, WEEK, 0)
end





-- =====================================
-- =====================================
-- ======= 2/ Side By Side =============
-- =====================================
-- =====================================

--- One part of what was spared: its color, its name, its figure.
--- @param drawing Drawing
--- @param x integer
--- @param y integer
--- @param w integer
--- @param color string
--- @param name string
--- @param count integer
local function draw_part(drawing, x, y, w, color, name, count)
	Shapes.box(drawing, x, y + 20, 90, 90, color, 30)
	local figures = Host.divide(w, 4)
	Shapes.write(drawing, x + 140, y, w - 140 - figures, drawing.small, "ink", name, "start", false)
	Shapes.write(drawing, x + w - figures, y, figures, drawing.small, "ink", Words.grouped(count), "end", true)
end

--- What was written without being typed, and what wrote it.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.origin(drawing, ask, facts)
	local all = Figures.sum(facts.days, ask.days - 1, 0)
	local whole = Figures.value(all, ask.metric)
	local suggested = all.suggested
	if suggested > whole then suggested = whole end
	local room = drawing.room
	local period = NO_TEXT
	if ask.columns > 2 then period = Words.period(ask.days) end
	Shapes.head(drawing, Words.name(ask.metric), period)
	local figure = Words.written(ask.metric, whole)
	Shapes.write(drawing, drawing.pad, drawing.top, room, 380, "ink", figure, "start", true)
	if ask.columns == 2 then
		Shapes.write(drawing, drawing.pad, drawing.top + 420, room, drawing.small, "muted", Words.period(ask.days), "start", false)
	end
	local bottom = drawing.h - drawing.pad
	local y = bottom - 560
	Shapes.box(drawing, drawing.pad, y, room, 130, "track", 65)
	if whole > 0 then
		local wide = Host.divide((whole - suggested) * room, whole)
		if suggested > 0 then
			Shapes.box(drawing, drawing.pad, y, room, 130, "soft", 65)
			if wide > room - 130 then wide = room - 130 end
		end
		if wide > 0 and wide < 130 then wide = 130 end
		Shapes.box(drawing, drawing.pad, y, wide, 130, "series", 65)
	end
	local typed = Words.name("expansions")
	local guessed = Host.text("widgets.suggestions")
	draw_part(drawing, drawing.pad, bottom - 320, room, "series", typed, whole - suggested)
	draw_part(drawing, drawing.pad, bottom - 130, room, "soft", guessed, suggested)
	drawing.said = Words.said_figure(ask.metric, ask.days, whole) .. " "
		.. Words.said_list(Host.text("widgets.origin"), typed .. " " .. Words.grouped(whole - suggested) .. ", " .. guessed .. " " .. Words.grouped(suggested))
end

--- The figures every widget of this file that shows several has, in their order.
--- @return list<string>
local function shown_figures()
	local out = {} --- @type list<string>
	Host.add(out, "speed")
	Host.add(out, "words")
	Host.add(out, "clean")
	return out
end

--- A period and the one before it.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.compare(drawing, ask, facts)
	local period = NO_TEXT
	if ask.columns > 2 then period = Words.period(ask.days) end
	Shapes.head(drawing, Host.text("widgets.compare"), period)
	local now = Figures.sum(facts.days, ask.days - 1, 0)
	local past = Figures.sum(facts.days, ask.days + ask.days - 1, ask.days)
	local top = drawing.top + 60
	local tall = drawing.h - drawing.pad - top
	local said = NO_TEXT
	local metrics = shown_figures()
	for i = 1, #metrics do
		local metric = Host.item(metrics, i)
		local figure = Words.written(metric, Figures.value(now, metric))
		local before = Words.fill(Host.text("widgets.before"), "value", Words.written(metric, Figures.value(past, metric)))
		local moved = Words.moved(Figures.change(facts.days, ask.days, metric))
		if ask.columns > 2 then
			local wide = Host.divide(drawing.room, 3)
			local x = drawing.pad + (i - 1) * wide
			local room = wide - 180
			if i > 1 then Shapes.box(drawing, x - 60, top, 12, tall, "track", 6) end
			Shapes.write(drawing, x, top, room, drawing.small, "muted", Words.name(metric), "start", false)
			Shapes.write(drawing, x, top + 210, room, 340, "ink", figure, "start", true)
			Shapes.write(drawing, x, top + 640, room, drawing.small, "muted", before, "start", false)
			Shapes.write(drawing, x, top + tall - 180, room, 180, "ink", moved, "start", true)
		else
			local y = top + (i - 1) * Host.divide(tall, 3)
			local half = Host.divide(drawing.room * 3, 5)
			Shapes.write(drawing, drawing.pad, y, drawing.room, drawing.small, "muted", Words.name(metric), "start", false)
			Shapes.write(drawing, drawing.pad, y + drawing.small + 30, half, 200, "ink", figure, "start", true)
			Shapes.write(drawing, drawing.pad + half, y + drawing.small + 90, drawing.room - half, drawing.small, "ink", moved, "end", true)
		end
		if i > 1 then said = said .. ", " end
		said = said .. Words.name(metric) .. " " .. figure .. " (" .. before .. ")"
	end
	drawing.said = Words.said_list(Host.text("widgets.compare") .. ", " .. Words.period(ask.days), said)
end

--- What each day of the week adds up to on average; the best one stands out and is named.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.weekdays(drawing, ask, facts)
	local values = Figures.by_weekday(facts.days, ask.days, ask.metric, facts.weekday)
	local best = Figures.place_of_largest(values)
	local period = NO_TEXT
	if ask.columns > 2 then period = Words.period(ask.days) end
	Shapes.head(drawing, Host.text("widgets.weekdays"), period)
	local room = drawing.room
	if best == 0 then
		Shapes.write(drawing, drawing.pad, drawing.top + 60, room, drawing.small, "muted", Host.text("widgets.nothing_yet"), "start", false)
		drawing.said = Words.said_list(Host.text("widgets.weekdays"), Host.text("widgets.nothing_yet"))
		return
	end
	local y = drawing.top
	Shapes.write(drawing, drawing.pad, y, room, 240, "ink", Host.text("widgets.long_weekday." .. Host.digits(best)), "start", true)
	local average = Words.fill(Words.fill(Host.text("widgets.average"), "name", Words.name(ask.metric)), "value",
		Words.written(ask.metric, Host.item(values, best)))
	Shapes.write(drawing, drawing.pad, y + 260, room, drawing.small, "muted", average, "start", false)
	y = y + 480
	local bottom = drawing.h - drawing.pad - drawing.small - 30
	Charts.paint_bars(drawing, values, drawing.pad, y, room, bottom - y, best, 0)
	local step = Host.divide(room, WEEK)
	local said = NO_TEXT
	for i = 1, WEEK do
		local color = "muted"
		if i == best then color = "ink" end
		Shapes.write(drawing, drawing.pad + (i - 1) * step, bottom + 50, step - Host.divide(step, 4), drawing.small, color,
			Host.text("widgets.weekday." .. Host.digits(i)), "center", i == best)
		if i > 1 then said = said .. ", " end
		said = said .. Host.text("widgets.long_weekday." .. Host.digits(i)) .. " " .. Words.written(ask.metric, Host.item(values, i))
	end
	drawing.said = Words.said_list(Host.text("widgets.weekdays") .. ", " .. Words.name(ask.metric), said)
end





-- =====================================
-- =====================================
-- ======= 3/ All Of Today =============
-- =====================================
-- =====================================

--- Figures of today in columns, each under its name.
--- @param drawing Drawing
--- @param names list<string>
--- @param figures list<string>
--- @param y integer
--- @param h integer
local function draw_columns(drawing, names, figures, y, h)
	local wide = Host.divide(drawing.room, #names)
	for i = 1, #names do
		local x = drawing.pad + (i - 1) * wide
		local room = wide - 180
		if i > 1 then Shapes.box(drawing, x - 60, y, 12, h, "track", 6) end
		local top = y + Host.divide(h - 520, 2)
		Shapes.write(drawing, x, top, room, 330, "ink", Host.item(figures, i), "start", true)
		Shapes.note(drawing, x, top + 370, room, h - 370 - Host.divide(h - 520, 2), "muted", Host.item(names, i))
	end
end

--- The speed of the last days and the goal of today, above the figures.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
--- @param y integer
--- @param h integer What each of the two takes in height.
local function draw_top(drawing, ask, facts, y, h)
	local room = drawing.room
	local third = Host.divide(room, 3)
	local speed = Figures.value(Figures.sum(facts.days, 0, 0), "speed")
	Shapes.write(drawing, drawing.pad, y, third, drawing.small, "muted", Words.name("speed"), "start", false)
	Shapes.write(drawing, drawing.pad, y + 180, third, 440, "ink", Words.written("speed", speed), "start", true)
	Shapes.write(drawing, drawing.pad, y + 680, third, drawing.small, "muted", Words.period(MONTH), "start", false)
	Charts.paint_curve(drawing, Figures.series(facts.days, MONTH, "speed"), drawing.pad + third + 100, y, room - third - 150, h - 60)
	local line = y + h + 80
	Shapes.box(drawing, drawing.pad, line, room, 12, "track", 6)
	local top = line + 90
	local across = h - 60
	local thick = Host.divide(across, 9)
	local value = Figures.value(Figures.sum(facts.days, 0, 0), ask.metric)
	local reached = 0
	if value > 0 then reached = value end
	local sweep = FULL_TURN
	if reached < ask.goal then sweep = Host.divide(reached * FULL_TURN, ask.goal) end
	Shapes.ring(drawing, drawing.pad, top, across, "track", thick, 0, FULL_TURN)
	Shapes.ring(drawing, drawing.pad, top, across, "vivid", thick, 0, sweep)
	local percent = Words.fill(Host.text("widgets.percent"), "n", Host.digits(Host.divide(reached * WHOLE, ask.goal)))
	local tall = Host.divide(across, 5)
	local inside = Host.divide(across * 3, 5)
	Shapes.write(drawing, drawing.pad + Host.divide(across - inside, 2), top + Host.divide(across - tall, 2), inside, tall, "ink", percent, "center", true)
	local x = drawing.pad + across + 200
	local rest = drawing.w - drawing.pad - x
	Shapes.write(drawing, x, top + 20, rest, drawing.small, "muted", Words.name(ask.metric), "start", false)
	Shapes.write(drawing, x, top + 180, rest, 260, "ink", Words.written(ask.metric, value), "start", true)
	Shapes.write(drawing, x, top + 460, rest, drawing.small, "muted",
		Words.fill(Host.text("widgets.of_goal"), "goal", Words.written(ask.metric, ask.goal)), "start", false)
	Charts.week_dots(drawing, ask, facts, x, rest, top + across, 60, false)
end

--- Everything about today, small or large.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
function M.dashboard(drawing, ask, facts)
	Shapes.head(drawing, Words.period(1), NO_TEXT)
	local today = Figures.sum(facts.days, 0, 0)
	local names = {} --- @type list<string>
	local figures = {} --- @type list<string>
	if ask.rows == 2 then
		for _, metric in ipairs(shown_figures()) do
			Host.add(names, Words.name(metric))
			Host.add(figures, Words.written(metric, Figures.value(today, metric)))
		end
	else
		Host.add(names, Words.name("clean"))
		Host.add(figures, Words.written("clean", Figures.value(today, "clean")))
		Host.add(names, Words.name("saved"))
		Host.add(figures, Words.written("saved", Figures.value(today, "saved")))
		Host.add(names, Words.name("time"))
		Host.add(figures, Words.written("time", Figures.value(today, "time")))
	end
	Host.add(names, Host.text("widgets.run"))
	Host.add(figures, Words.grouped(Figures.run(facts.days, ask.metric, ask.goal)))
	local top = drawing.top + 60
	local bottom = drawing.h - drawing.pad
	if ask.rows > 2 then
		local each = Host.divide(bottom - top - 1100, 2)
		draw_top(drawing, ask, facts, top, each)
		top = bottom - 780
		Shapes.box(drawing, drawing.pad, top - 90, drawing.room, 12, "track", 6)
	end
	draw_columns(drawing, names, figures, top, bottom - top)
	local said = NO_TEXT
	if ask.rows > 2 then
		said = Words.name("speed") .. " " .. Words.written("speed", Figures.value(today, "speed")) .. ", "
			.. Words.name(ask.metric) .. " " .. Words.written(ask.metric, Figures.value(today, ask.metric)) .. ", "
	end
	for i = 1, #names do
		if i > 1 then said = said .. ", " end
		said = said .. Host.item(names, i) .. " " .. Host.item(figures, i)
	end
	drawing.said = Words.said_list(Words.period(1), said)
end

return M
