--- common/metrics/engine/widgets/widget_drawing.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Their Drawing
--- DESCRIPTION:
--- Turns what a widget is asked and what the statistics say into a list of shapes and
--- one sentence. Written in the small shared Lua: codegen-widgets.cjs turns it into
--- AutoHotkey for Windows. GDI+, hs.canvas and Cairo only paint the shapes, and the
--- page of the widgets shows the same ones.
---
--- FEATURES & RATIONALE:
--- 1. A length is in tenths of a unit; the painter multiplies it by the size the user
---    chose and by the scale of the screen. No pixel is known here.
--- 2. A color is the name of a role; the palette of the appearance and of the color
---    the user chose gives its value.
--- 3. A text has a box. A painter that measures it wider makes it smaller, so no
---    language and no font leaves the box.
--- 4. Statistics that are off, or hold nothing yet, are said in words: never a zero.
--- 5. The sentence says everything the picture shows, for a screen reader.
--- ==============================================================================

local Host = require("metrics.engine.widgets.widget_host")
local Figures = require("metrics.engine.widgets.widget_figures")

local M = {}

-- One cell of the desktop's grid, the space between two, and the margin inside a widget.
local CELL = 880
local GAP = 120
local PAD = 130
local RADIUS = 220
local TITLE_TALL = 135
local SMALL_TALL = 125
local LINE = 180
-- What the letters take of the box of a text, where they stand in it, in percent, and how
-- small those of a note may be.
local LETTERS = 90
local BASELINE = 82
local LEAST_NOTE = 70
local WEEK = 7
local HOURS = 24
local FULL_TURN = 360
local QUARTER_TURN = 90
local NOTE_STEP = 5
local HEAT_STEPS = 5
local NO_TEXT = ""

--- One thing to paint.
--- @class Shape
--- @field kind string "box", "text", "note" (a text of several lines), "ring", "line" or "area".
--- @field x integer
--- @field y integer
--- @field w integer
--- @field h integer
--- @field color string The name of a role.
--- @field size integer The rounding of a box, the size of a text's letters, the thickness of a ring or a line.
--- @field least integer How small the letters may be made so the text stays in its box.
--- @field step integer What the letters of a note lose each time it does not fit.
--- @field foot integer Where the letters of a text of one line stand, from the top of the drawing.
--- @field text string
--- @field align string "start", "center" or "end".
--- @field strong boolean A text in bold.
--- @field turn integer Where a ring starts, in degrees clockwise from its right, as every system counts.
--- @field sweep integer How far it goes, in degrees.
--- @field points list<integer> The places of a line or an area: x, y, x, y…

--- A widget, ready to paint.
--- @class Drawing
--- @field w integer
--- @field h integer
--- @field said string What a screen reader says.
--- @field shapes list<Shape>

--- What the user asked of a widget.
--- @class Ask
--- @field form string A form of widgets.toml.
--- @field metric string
--- @field columns integer
--- @field rows integer
--- @field days integer The period.
--- @field goal integer What a day must reach.
--- @field mirrored boolean Whether the language reads from right to left.





-- =====================================
-- =====================================
-- ======= 1/ Shapes ===================
-- =====================================
-- =====================================

--- The length of some cells and of the spaces between them.
--- @param cells integer
--- @return integer
function M.length(cells)
	return cells * CELL + (cells - 1) * GAP
end

--- @param kind string
--- @param x integer
--- @param y integer
--- @param w integer
--- @param h integer
--- @param color string
--- @param size integer
--- @return Shape
local function shape(kind, x, y, w, h, color, size)
	local points = {} --- @type list<integer>
	local made = { kind = kind, x = x, y = y, w = w, h = h, color = color, size = size, text = NO_TEXT, align = "start",
		strong = false, turn = 0, sweep = 0, least = 0, step = 0, foot = 0,
		points = points } --- @type Shape
	return made
end

--- @param drawing Drawing
--- @param x integer
--- @param y integer
--- @param w integer
--- @param h integer
--- @param color string
--- @param size integer
local function box(drawing, x, y, w, h, color, size)
	if w > 0 and h > 0 then Host.add(drawing.shapes, shape("box", x, y, w, h, color, size)) end
end

--- @param drawing Drawing
--- @param x integer
--- @param y integer
--- @param w integer
--- @param h integer
--- @param color string
--- @param text string
--- @param align string
--- @param strong boolean
local function write(drawing, x, y, w, h, color, text, align, strong)
	if text == NO_TEXT then return end
	local made = shape("text", x, y, w, h, color, Host.divide(h * LETTERS, 100))
	made.foot = y + Host.divide(h * BASELINE, 100)
	made.text = text
	made.align = align
	made.strong = strong
	Host.add(drawing.shapes, made)
end

--- A text of several lines, made smaller when it does not fit.
--- @param drawing Drawing
--- @param x integer
--- @param y integer
--- @param w integer
--- @param h integer
--- @param color string
--- @param text string
local function note(drawing, x, y, w, h, color, text)
	local made = shape("note", x, y, w, h, color, SMALL_TALL)
	made.least = LEAST_NOTE
	made.step = NOTE_STEP
	made.text = text
	Host.add(drawing.shapes, made)
end

--- A part of a circle, from the top and clockwise.
--- @param drawing Drawing
--- @param x integer
--- @param y integer
--- @param across integer
--- @param color string
--- @param size integer
--- @param turn integer
--- @param sweep integer
local function ring(drawing, x, y, across, color, size, turn, sweep)
	if sweep <= 0 then return end
	local made = shape("ring", x, y, across, across, color, size)
	made.turn = turn - QUARTER_TURN
	made.sweep = sweep
	Host.add(drawing.shapes, made)
end

--- The drawing as a language that reads from right to left has it: every place from the other side, clocks aside.
--- @param drawing Drawing
local function mirror(drawing)
	for _, made in ipairs(drawing.shapes) do
		made.x = drawing.w - made.x - made.w
		if made.align == "start" then made.align = "end" elseif made.align == "end" then made.align = "start" end
		local points = {} --- @type list<integer>
		local is_x = true
		for _, place in ipairs(made.points) do
			if is_x then Host.add(points, drawing.w - place) else Host.add(points, place) end
			is_x = not is_x
		end
		made.points = points
	end
end





-- =====================================
-- =====================================
-- ======= 2/ Words ====================
-- =====================================
-- =====================================

--- @param count integer
--- @return string
local function grouped(count)
	return Host.grouped(count, Host.text("widgets.thousand"))
end

--- @param text string
--- @param name string
--- @param value string
--- @return string
local function fill_one(text, name, value)
	local values = {} --- @type list<string>
	Host.add(values, name)
	Host.add(values, value)
	return Host.fill(text, values)
end

--- @param count integer
--- @return string
local function days_text(count)
	if count == 1 then return Host.text("widgets.run_day") end
	return fill_one(Host.text("widgets.run_days"), "n", grouped(count))
end

--- A figure as it is written: « 2 h 08 » for a time, « 96 % » for a share.
--- @param metric string
--- @param value integer
--- @return string
function M.written(metric, value)
	if value == Figures.none() then return "–" end
	if metric == "clean" then return fill_one(Host.text("widgets.percent"), "n", Host.digits(value)) end
	if metric == "time" then
		if value < 60 then return fill_one(Host.text("widgets.minutes"), "n", Host.digits(value)) end
		local hours = Host.divide(value, 60)
		if hours * 60 == value then return fill_one(Host.text("widgets.whole_hours"), "h", grouped(hours)) end
		local minutes = Host.digits(value - hours * 60)
		if value - hours * 60 < 10 then minutes = "0" .. minutes end
		return fill_one(fill_one(Host.text("widgets.hours"), "h", grouped(hours)), "m", minutes)
	end
	return grouped(value)
end

--- @param metric string
--- @return string
local function name_of(metric)
	return Host.text("widgets.metric." .. metric)
end

--- @param days integer
--- @return string
local function period_of(days)
	return Host.text("widgets.period." .. Host.digits(days))
end

--- How the figure moved: « +12 % », nothing when it did not.
--- @param change integer
--- @return string
local function moved(change)
	if change == 0 then return NO_TEXT end
	if change > 0 then return "▲ " .. fill_one(Host.text("widgets.percent"), "n", Host.digits(change)) end
	return "▼ " .. fill_one(Host.text("widgets.percent"), "n", Host.digits(0 - change))
end

--- « Records: speed 82, words 2 400. »
--- @param name string
--- @param list string
--- @return string
local function said_list(name, list)
	local values = {} --- @type list<string>
	Host.add(values, "name")
	Host.add(values, name)
	Host.add(values, "list")
	Host.add(values, list)
	return Host.fill(Host.text("widgets.said_list"), values)
end

--- « Words typed. Today: 1 240. »
--- @param ask Ask
--- @param value integer
--- @return string
local function said_figure(ask, value)
	local values = {} --- @type list<string>
	Host.add(values, "name")
	Host.add(values, name_of(ask.metric))
	Host.add(values, "period")
	Host.add(values, period_of(ask.days))
	Host.add(values, "value")
	if value == Figures.none() then
		Host.add(values, Host.text("widgets.nothing_yet"))
	else
		Host.add(values, M.written(ask.metric, value))
	end
	return Host.fill(Host.text("widgets.said_figure"), values)
end





-- =====================================
-- =====================================
-- ======= 3/ Parts ====================
-- =====================================
-- =====================================

--- The title at the top, and a short text at its end.
--- @param drawing Drawing
--- @param title string
--- @param aside string
local function head(drawing, title, aside)
	local room = drawing.w - PAD - PAD
	if aside == NO_TEXT then
		write(drawing, PAD, PAD, room, TITLE_TALL, "muted", title, "start", true)
		return
	end
	local third = Host.divide(room, 3)
	write(drawing, PAD, PAD, room - third, TITLE_TALL, "muted", title, "start", true)
	write(drawing, PAD + room - third, PAD, third, TITLE_TALL, "muted", aside, "end", false)
end

--- Bars side by side, the one marked in full color.
--- @param drawing Drawing
--- @param values list<integer>
--- @param x integer
--- @param y integer
--- @param w integer
--- @param h integer
--- @param marked integer The place of the one that stands out; 0 for all of them.
--- @param goal integer A bar that reaches it stands out too; 0 for no goal.
local function bars(drawing, values, x, y, w, h, marked, goal)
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
			box(drawing, left, y + h - 16, step - space, 16, "track", 8)
		else
			local color = "soft"
			if marked == 0 or i == marked or (goal > 0 and value >= goal) then color = "series" end
			local rounding = round
			if tall < rounding + rounding then rounding = Host.divide(tall, 2) end
			box(drawing, left, y + h - tall, step - space, tall, color, rounding)
		end
	end
	if goal > 0 and most > 0 then
		box(drawing, x, y + h - Host.divide(goal * h, most), w - space, 10, "muted", 5)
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
		write(drawing, x + (i - 1) * step, y, w, SMALL_TALL, color, Host.text("widgets.weekday." .. Host.digits(day)), "center",
			i == WEEK)
	end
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
local function curve(drawing, values, x, y, w, h)
	local most = Figures.largest(values)
	if most == 0 then
		box(drawing, x, y + h - 10, w, 10, "track", 5)
		return
	end
	local floor = smallest(values)
	floor = floor - Host.divide(most - floor, 3)
	if floor < 0 then floor = 0 end
	local line = shape("line", x, y, w, h, "vivid", 28)
	local area = shape("area", x, y, w, h, "wash", 0)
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
	box(drawing, x, y + h, w, 10, "track", 5)
	box(drawing, last - 45, Host.item(line.points, count) - 45, 90, 90, "vivid", 45)
end





-- =====================================
-- =====================================
-- ======= 4/ Forms ====================
-- =====================================
-- =====================================

--- One figure in one cell: the period, the figure, its name on two lines.
--- @param drawing Drawing
--- @param ask Ask
--- @param value integer
local function draw_one_cell(drawing, ask, value)
	local room = drawing.w - PAD - PAD
	write(drawing, PAD, PAD - 20, room, SMALL_TALL, "muted", Host.text("widgets.short_period." .. Host.digits(ask.days)), "start",
		false)
	write(drawing, PAD, PAD + 135, room, 240, "ink", M.written(ask.metric, value), "start", true)
	note(drawing, PAD, PAD + 405, room, drawing.h - PAD - PAD - 345, "muted", name_of(ask.metric))
end

--- One figure, large; the days that led to it when there is room.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_figure(drawing, ask, facts)
	local value = Figures.value(Figures.sum(facts.days, ask.days - 1, 0), ask.metric)
	drawing.said = said_figure(ask, value)
	if ask.columns == 1 then
		draw_one_cell(drawing, ask, value)
		return
	end
	local room = drawing.w - PAD - PAD
	local tall = 300
	if ask.rows > 1 then tall = 440 end
	head(drawing, name_of(ask.metric), NO_TEXT)
	local top = PAD + LINE
	write(drawing, PAD, top, room, tall, "ink", M.written(ask.metric, value), "start", true)
	local below = top + tall + 35
	local half = Host.divide(room * 2, 3)
	write(drawing, PAD, below, half, SMALL_TALL, "muted", period_of(ask.days), "start", false)
	write(drawing, PAD + half, below, room - half, SMALL_TALL, "muted", moved(Figures.change(facts.days, ask.days, ask.metric)),
		"end", false)
	if ask.rows == 1 then return end
	local y = below + SMALL_TALL + 100
	bars(drawing, Figures.series(facts.days, WEEK, ask.metric), PAD, y, room, drawing.h - PAD - y, WEEK, 0)
end

--- The goal of the day, a ring that closes.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_goal(drawing, ask, facts)
	local value = Figures.value(Figures.sum(facts.days, 0, 0), ask.metric)
	local reached = value
	if reached < 0 then reached = 0 end
	local across = drawing.h - PAD - PAD
	local thick = Host.divide(across, 9)
	ring(drawing, PAD, PAD, across, "track", thick, 0, FULL_TURN)
	local sweep = FULL_TURN
	if reached < ask.goal then sweep = Host.divide(reached * FULL_TURN, ask.goal) end
	ring(drawing, PAD, PAD, across, "vivid", thick, 0, sweep)
	local inside = Host.divide(across * 3, 5)
	local left = PAD + Host.divide(across - inside, 2)
	local percent = fill_one(Host.text("widgets.percent"), "n", Host.digits(Host.divide(reached * 100, ask.goal)))
	local goal = fill_one(Host.text("widgets.of_goal"), "goal", M.written(ask.metric, ask.goal))
	local text = Host.divide(across, 5)
	if ask.columns > ask.rows then
		write(drawing, left, PAD + Host.divide(across - text, 2), inside, text, "ink", percent, "center", true)
		local x = PAD + across + PAD
		local room = drawing.w - x - PAD
		local middle = Host.divide(drawing.h, 2)
		write(drawing, x, middle - 290, room, TITLE_TALL, "muted", name_of(ask.metric), "start", true)
		write(drawing, x, middle - 110, room, 240, "ink", M.written(ask.metric, value), "start", true)
		write(drawing, x, middle + 180, room, SMALL_TALL, "muted", goal, "start", false)
	else
		write(drawing, left, PAD + Host.divide(across - text, 2) - 60, inside, text, "ink", M.written(ask.metric, value),
			"center", true)
		write(drawing, left, PAD + Host.divide(across + text, 2), inside, SMALL_TALL, "muted", goal, "center", false)
	end
	drawing.said = said_figure(ask, value) .. " " .. fill_one(Host.text("widgets.said_goal"), "goal", M.written(ask.metric, ask.goal))
end

--- How many days in a row reached the goal, and the days of the week.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_run(drawing, ask, facts)
	local count = Figures.run(facts.days, ask.metric, ask.goal)
	local longest = Figures.longest_run(facts.days, ask.metric, ask.goal)
	local room = drawing.w - PAD - PAD
	head(drawing, Host.text("widgets.run"), NO_TEXT)
	local text = days_text(count)
	local best = fill_one(Host.text("widgets.run_longest"), "n", grouped(longest))
	local tall = 250
	if ask.rows > 1 then tall = 380 end
	local top = PAD + LINE
	write(drawing, PAD, top, room, tall, "ink", text, "start", true)
	drawing.said = said_list(Host.text("widgets.run"), text) .. " " .. best .. "."
	local step = Host.divide(room, WEEK)
	local dot = Host.divide(step * 3, 4)
	if ask.rows == 1 then dot = Host.divide(step, 2) end
	local y = drawing.h - PAD - dot + 20
	if ask.rows > 1 then
		write(drawing, PAD, top + tall + 40, room, SMALL_TALL, "muted", best, "start", false)
		y = drawing.h - PAD - dot - SMALL_TALL - 40
		week_days(drawing, facts, PAD, y + dot + 40, step, dot)
	end
	local values = Figures.series(facts.days, WEEK, ask.metric)
	for i = 1, WEEK do
		local color = "track"
		if Host.item(values, i) >= ask.goal then color = "vivid" end
		box(drawing, PAD + (i - 1) * step, y, dot, dot, color, Host.divide(dot, 2))
	end
end

--- The figure of the period and what is said beside it, above a chart.
--- @param drawing Drawing
--- @param ask Ask
--- @param value integer
--- @param aside string
--- @return integer Where the chart begins.
local function chart_head(drawing, ask, value, aside)
	local room = drawing.w - PAD - PAD
	local y = PAD + LINE
	local tall = 240
	if ask.columns > 2 then
		head(drawing, name_of(ask.metric), period_of(ask.days))
		local half = Host.divide(room, 2)
		write(drawing, PAD, y, half, tall, "ink", M.written(ask.metric, value), "start", true)
		write(drawing, PAD + half, y + tall - SMALL_TALL - 20, room - half, SMALL_TALL, "muted", aside, "end", false)
		return y + tall + 90
	end
	head(drawing, name_of(ask.metric), NO_TEXT)
	write(drawing, PAD, y, room, tall, "ink", M.written(ask.metric, value), "start", true)
	write(drawing, PAD, y + tall + 20, room, SMALL_TALL, "muted", period_of(ask.days), "start", false)
	return y + tall + SMALL_TALL + 100
end

--- The last days as bars, with the goal across them.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_bars(drawing, ask, facts)
	local values = Figures.series(facts.days, ask.days, ask.metric)
	local value = Figures.value(Figures.sum(facts.days, ask.days - 1, 0), ask.metric)
	local best = fill_one(Host.text("widgets.best_day"), "value", M.written(ask.metric, Figures.largest(values)))
	local room = drawing.w - PAD - PAD
	local y = chart_head(drawing, ask, value, best)
	local bottom = drawing.h - PAD
	if ask.days == WEEK then
		bottom = bottom - SMALL_TALL - 30
		local step = Host.divide(room, WEEK)
		week_days(drawing, facts, PAD, bottom + 50, step, step - Host.divide(step, 4))
	end
	bars(drawing, values, PAD, y, room, bottom - y, #values, ask.goal)
	drawing.said = said_figure(ask, value) .. " " .. best .. "."
end

--- The figure day after day, as a curve.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_curve(drawing, ask, facts)
	local values = Figures.series(facts.days, ask.days, ask.metric)
	local value = Figures.value(Figures.sum(facts.days, ask.days - 1, 0), ask.metric)
	local y = chart_head(drawing, ask, value, moved(Figures.change(facts.days, ask.days, ask.metric)))
	curve(drawing, values, PAD + 45, y, drawing.w - PAD - PAD - 90, drawing.h - PAD - 10 - y)
	drawing.said = said_figure(ask, value) .. " "
		.. fill_one(Host.text("widgets.best_day"), "value", M.written(ask.metric, Figures.largest(values))) .. "."
end

--- One square a day, week after week, darker when more was typed.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_calendar(drawing, ask, facts)
	head(drawing, name_of(ask.metric), NO_TEXT)
	local top = PAD + LINE + 60
	local step = Host.divide(drawing.h - PAD - top, WEEK)
	local space = Host.divide(step, 6)
	local weeks = Host.divide(drawing.w - PAD - PAD + space, step)
	local count = (weeks - 1) * WEEK + facts.weekday
	local values = Figures.series(facts.days, count, ask.metric)
	local most = Figures.largest(values)
	local active = 0
	local left = PAD + Host.divide(drawing.w - PAD - PAD + space - weeks * step, 2)
	for i = 1, count do
		local value = Host.item(values, i)
		local column = Host.divide(i - 1, WEEK)
		local color = "track"
		if value > 0 and most > 0 then
			active = active + 1
			color = "heat" .. Host.digits(1 + Host.divide((value - 1) * HEAT_STEPS, most))
		end
		box(drawing, left + column * step, top + (i - 1 - column * WEEK) * step, step - space, step - space, color,
			Host.divide(step, 5))
	end
	local said = {} --- @type list<string>
	Host.add(said, "name")
	Host.add(said, name_of(ask.metric))
	Host.add(said, "weeks")
	Host.add(said, Host.digits(weeks))
	Host.add(said, "days")
	Host.add(said, Host.digits(active))
	Host.add(said, "best")
	Host.add(said, M.written(ask.metric, most))
	drawing.said = Host.fill(Host.text("widgets.said_calendar"), said)
end

--- « 14 h » of the interface.
--- @param hour integer
--- @return string
local function hour_text(hour)
	return fill_one(Host.text("widgets.hour"), "h", Host.digits(hour))
end

--- The hours of the day somebody types the most.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_hours(drawing, ask, facts)
	head(drawing, Host.text("widgets.hours_title"), period_of(ask.days))
	local room = drawing.w - PAD - PAD
	local best = Figures.place_of_largest(facts.hours)
	local y = PAD + LINE + 70
	local bottom = drawing.h - PAD - SMALL_TALL - 60
	bars(drawing, facts.hours, PAD, y, room, bottom - y, best, 0)
	local quarter = Host.divide(room, 4)
	for i = 0, 3 do
		write(drawing, PAD + i * quarter, bottom + 60, quarter, SMALL_TALL, "muted", hour_text(i * 6), "start", false)
	end
	if best == 0 then
		drawing.said = said_list(Host.text("widgets.hours_title"), Host.text("widgets.nothing_yet"))
	else
		drawing.said = fill_one(Host.text("widgets.said_hours"), "hour", hour_text(best - 1))
	end
end

--- What came the most often: a name, a bar, a count.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_ranking(drawing, ask, facts)
	local title = Host.text("widgets.ranking." .. ask.metric)
	head(drawing, title, NO_TEXT)
	local room = drawing.w - PAD - PAD
	local top = PAD + LINE + 50
	local tall = 285
	local lines = Host.divide(drawing.h - PAD - top + 40, tall)
	local most = 0
	local said = NO_TEXT
	local at = 0
	for _, rank in ipairs(facts.ranks) do
		if at < lines then
			if most == 0 then most = rank.count end
			local y = top + at * tall
			local count = grouped(rank.count)
			local end_room = Host.divide(room, 4)
			write(drawing, PAD, y, room - end_room, SMALL_TALL, "ink", rank.name, "start", false)
			write(drawing, PAD + room - end_room, y, end_room, SMALL_TALL, "muted", count, "end", false)
			box(drawing, PAD, y + SMALL_TALL + 40, room, 36, "track", 18)
			local wide = Host.divide(rank.count * room, most)
			if wide < 36 then wide = 36 end
			box(drawing, PAD, y + SMALL_TALL + 40, wide, 36, "vivid", 18)
			if at > 0 then said = said .. ", " end
			said = said .. rank.name .. " " .. count
			at = at + 1
		end
	end
	if at == 0 then
		write(drawing, PAD, top, room, SMALL_TALL, "muted", Host.text("widgets.nothing_yet"), "start", false)
		said = said .. Host.text("widgets.nothing_yet")
	end
	drawing.said = said_list(title, said)
end

--- The keys tapped and the same keys held, as two parts of one bar.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_split(drawing, ask, facts)
	local all = Figures.sum(facts.days, ask.days - 1, 0)
	local whole = all.taps + all.holds
	local room = drawing.w - PAD - PAD
	head(drawing, Host.text("widgets.split"), NO_TEXT)
	local taps = fill_one(Host.text("widgets.tapped"), "n", grouped(all.taps))
	local holds = fill_one(Host.text("widgets.held"), "n", grouped(all.holds))
	local y = PAD + LINE + 50
	box(drawing, PAD, y, room, 130, "track", 65)
	if whole > 0 then
		local wide = Host.divide(all.taps * room, whole)
		if wide > room - 130 then wide = room - 130 end
		if wide < 130 then wide = 130 end
		box(drawing, PAD, y, room, 130, "soft", 65)
		box(drawing, PAD, y, wide, 130, "series", 65)
	end
	local half = Host.divide(room, 2)
	write(drawing, PAD, y + 190, half, SMALL_TALL, "ink", taps, "start", true)
	write(drawing, PAD + half, y + 190, room - half, SMALL_TALL, "ink", holds, "end", false)
	drawing.said = said_list(Host.text("widgets.split"), taps .. ", " .. holds)
end

--- The best this computer knows: a speed, a day, a run.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_records(drawing, ask, facts)
	head(drawing, Host.text("widgets.records"), NO_TEXT)
	local room = drawing.w - PAD - PAD
	local count = #facts.days
	local top = PAD + LINE + 60
	local step = Host.divide(drawing.h - PAD - top, 3)
	local names = {} --- @type list<string>
	local values = {} --- @type list<string>
	Host.add(names, name_of("speed"))
	Host.add(values, M.written("speed", Figures.largest(Figures.series(facts.days, count, "speed"))))
	Host.add(names, name_of("words"))
	Host.add(values, M.written("words", Figures.largest(Figures.series(facts.days, count, "words"))))
	Host.add(names, Host.text("widgets.run"))
	Host.add(values, days_text(Figures.longest_run(facts.days, ask.metric, ask.goal)))
	local said = NO_TEXT
	for i = 1, 3 do
		local y = top + (i - 1) * step
		write(drawing, PAD, y, room, SMALL_TALL, "muted", Host.item(names, i), "start", false)
		write(drawing, PAD, y + SMALL_TALL + 30, room, 200, "ink", Host.item(values, i), "start", true)
		if i > 1 then said = said .. ", " end
		said = said .. Host.item(names, i) .. " " .. Host.item(values, i)
	end
	drawing.said = said_list(Host.text("widgets.records"), said)
end

--- The speed of this moment, on a dial that goes up to one and a half times the goal.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_dial(drawing, ask, facts)
	local across = drawing.h - PAD - PAD
	local thick = Host.divide(across, 9)
	local most = ask.goal + Host.divide(ask.goal, 2)
	local x = Host.divide(drawing.w - across, 2)
	ring(drawing, x, PAD, across, "track", thick, 225, 270)
	local sweep = 0
	if facts.live > 0 then sweep = Host.divide(facts.live * 270, most) end
	if sweep > 270 then sweep = 270 end
	ring(drawing, x, PAD, across, "vivid", thick, 225, sweep)
	local inside = Host.divide(across * 3, 5)
	local left = x + Host.divide(across - inside, 2)
	local text = Host.divide(across, 4)
	local top = PAD + Host.divide(across - text, 2)
	write(drawing, left, top - 40, inside, text, "ink", M.written("speed", facts.live), "center", true)
	write(drawing, left, top + text + 10, inside, SMALL_TALL, "muted", Host.text("widgets.unit_speed"), "center", false)
	if facts.live == Figures.none() then
		drawing.said = said_list(Host.text("widgets.live"), Host.text("widgets.nothing_yet"))
	else
		drawing.said = said_list(Host.text("widgets.live"), M.written("speed", facts.live))
	end
end





-- =====================================
-- =====================================
-- ======= 5/ A widget =================
-- =====================================
-- =====================================

--- A widget that has no figure to show says why.
--- @param drawing Drawing
--- @param ask Ask
--- @param title string
--- @param state string
local function draw_reason(drawing, ask, title, state)
	local text = Host.text("widgets.state." .. state)
	drawing.said = title .. ". " .. text
	local top = PAD
	if ask.columns == 1 then text = Host.text("widgets.short_state." .. state) end
	if ask.rows > 1 then
		head(drawing, title, NO_TEXT)
		top = PAD + LINE + 40
	end
	note(drawing, PAD, top, drawing.w - PAD - PAD, drawing.h - PAD - top, "ink", text)
end

--- The name of a widget, for its title and for the page.
--- @param ask Ask
--- @return string
function M.title(ask)
	if ask.form == "run" then return Host.text("widgets.run") end
	if ask.form == "hours" then return Host.text("widgets.hours_title") end
	if ask.form == "ranking" then return Host.text("widgets.ranking." .. ask.metric) end
	if ask.form == "split" then return Host.text("widgets.split") end
	if ask.form == "records" then return Host.text("widgets.records") end
	if ask.form == "dial" then return Host.text("widgets.live") end
	return name_of(ask.metric)
end

--- @param ask Ask
--- @param facts Facts
--- @return Drawing
function M.draw(ask, facts)
	local shapes = {} --- @type list<Shape>
	local drawing = { w = M.length(ask.columns), h = M.length(ask.rows), said = NO_TEXT, shapes = shapes } --- @type Drawing
	box(drawing, 0, 0, drawing.w, drawing.h, "ground", RADIUS)
	if facts.state ~= "ok" then
		draw_reason(drawing, ask, M.title(ask), facts.state)
	elseif ask.form == "goal" then
		draw_goal(drawing, ask, facts)
	elseif ask.form == "run" then
		draw_run(drawing, ask, facts)
	elseif ask.form == "bars" then
		draw_bars(drawing, ask, facts)
	elseif ask.form == "curve" then
		draw_curve(drawing, ask, facts)
	elseif ask.form == "calendar" then
		draw_calendar(drawing, ask, facts)
	elseif ask.form == "hours" then
		draw_hours(drawing, ask, facts)
	elseif ask.form == "ranking" then
		draw_ranking(drawing, ask, facts)
	elseif ask.form == "split" then
		draw_split(drawing, ask, facts)
	elseif ask.form == "records" then
		draw_records(drawing, ask, facts)
	elseif ask.form == "dial" then
		draw_dial(drawing, ask, facts)
	else
		draw_figure(drawing, ask, facts)
	end
	if ask.mirrored then mirror(drawing) end
	return drawing
end






-- =====================================
-- =====================================
-- ======= 6/ For The Page =============
-- =====================================
-- =====================================

--- @param name string
--- @param value string
--- @return string
local function text_field(name, value)
	return "\"" .. name .. "\":" .. Host.quote(value) .. ","
end

--- @param name string
--- @param value integer
--- @return string
local function number_field(name, value)
	return "\"" .. name .. "\":" .. Host.digits(value) .. ","
end

--- @param made Shape
--- @return string
local function shape_json(made)
	local points = {} --- @type list<string>
	for _, place in ipairs(made.points) do Host.add(points, Host.digits(place)) end
	local strong = "false"
	if made.strong then strong = "true" end
	return "{" .. text_field("kind", made.kind) .. number_field("x", made.x) .. number_field("y", made.y)
		.. number_field("w", made.w) .. number_field("h", made.h) .. text_field("color", made.color)
		.. number_field("size", made.size) .. number_field("least", made.least) .. number_field("step", made.step) .. number_field("foot", made.foot)
		.. text_field("text", made.text) .. text_field("align", made.align)
		.. "\"strong\":" .. strong .. "," .. number_field("turn", made.turn) .. number_field("sweep", made.sweep)
		.. "\"points\":[" .. Host.join(points, ",") .. "]}"
end

--- A drawing as JSON.
--- @param drawing Drawing
--- @return string
function M.json(drawing)
	local shapes = {} --- @type list<string>
	for _, made in ipairs(drawing.shapes) do Host.add(shapes, shape_json(made)) end
	return "{" .. number_field("w", drawing.w) .. number_field("h", drawing.h) .. text_field("said", drawing.said)
		.. "\"shapes\":[" .. Host.join(shapes, ",") .. "]}"
end

return M
