--- common/metrics/engine/view/widgets/widget_drawing.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Their Drawing
--- DESCRIPTION:
--- Turns what a widget is asked and what the statistics say into a list of shapes and
--- one sentence. Written in the small shared Lua: codegen-widgets.cjs turns it into
--- AutoHotkey for Windows. The shapes are those of widget_shapes.lua, the widgets that
--- tell days one by one are in widget_charts.lua, those that sum up in widget_sums.lua.
---
--- FEATURES & RATIONALE:
--- 1. Statistics that are off, or hold nothing yet, are said in words: never a zero.
--- 2. The sentence says everything the picture shows, for a screen reader.
--- ==============================================================================

local Host = require("metrics.engine.view.widgets.widget_host")
local Figures = require("metrics.engine.view.widgets.widget_figures")
local Shapes = require("metrics.engine.view.widgets.widget_shapes")
local Words = require("metrics.engine.view.widgets.widget_words")
local Charts = require("metrics.engine.view.widgets.widget_charts")
local Sums = require("metrics.engine.view.widgets.widget_sums")
local Keyboard = require("metrics.engine.view.widgets.widget_keyboard")

local M = {}

local FULL_TURN = 360
local NO_TEXT = ""





-- =====================================
-- =====================================
-- ======= 1/ Forms ====================
-- =====================================
-- =====================================

--- The goal of the day as a bar, on one line of cells.
--- @param drawing Drawing
--- @param name string
--- @param text string
--- @param percent string
--- @param reached integer
--- @param goal integer
local function goal_bar(drawing, name, text, percent, reached, goal)
	local room = drawing.room
	Shapes.head(drawing, name, percent)
	Shapes.write(drawing, drawing.pad, drawing.top, room, 200, "ink", text, "start", true)
	local y = drawing.h - drawing.pad - 130
	Shapes.box(drawing, drawing.pad, y, room, 130, "track", 65)
	local wide = room
	if reached < goal then wide = Host.divide(reached * room, goal) end
	if wide > 0 and wide < 130 then wide = 130 end
	Shapes.box(drawing, drawing.pad, y, wide, 130, "vivid", 65)
end

--- The goal of the day, a ring that closes.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_goal(drawing, ask, facts)
	local value = Figures.value(Figures.sum(facts.days, 0, 0), ask.metric)
	local reached = value
	if reached < 0 then reached = 0 end
	local percent = Words.fill(Host.text("widgets.percent"), "n", Host.digits(Host.divide(reached * 100, ask.goal)))
	local goal = Words.fill(Host.text("widgets.of_goal"), "goal", Words.written(ask.metric, ask.goal))
	drawing.said = Words.said_figure(ask.metric, ask.days, value) .. " "
		.. Words.fill(Host.text("widgets.said_goal"), "goal", Words.written(ask.metric, ask.goal))
	if ask.columns > 2 and ask.rows == 1 then
		goal_bar(drawing, Words.name(ask.metric), Words.written(ask.metric, value) .. " " .. goal, percent, reached, ask.goal)
		return
	end
	local across = drawing.h - drawing.pad - drawing.pad
	local thick = Host.divide(across, 9)
	Shapes.ring(drawing, drawing.pad, drawing.pad, across, "track", thick, 0, FULL_TURN)
	local sweep = FULL_TURN
	if reached < ask.goal then sweep = Host.divide(reached * FULL_TURN, ask.goal) end
	Shapes.ring(drawing, drawing.pad, drawing.pad, across, "vivid", thick, 0, sweep)
	local inside = Host.divide(across * 3, 5)
	local left = drawing.pad + Host.divide(across - inside, 2)
	local text = Host.divide(across, 5)
	if ask.columns == 1 then
		text = Host.divide(across, 3)
		Shapes.write(drawing, left, drawing.pad + Host.divide(across - text, 2), inside, text, "ink", percent, "center", true)
		return
	end
	if ask.columns > ask.rows then
		Shapes.write(drawing, left, drawing.pad + Host.divide(across - text, 2), inside, text, "ink", percent, "center", true)
		local x = drawing.pad + across + drawing.pad
		local room = drawing.w - x - drawing.pad
		local middle = Host.divide(drawing.h, 2)
		Shapes.write(drawing, x, middle - 290, room, drawing.title, "muted", Words.name(ask.metric), "start", true)
		Shapes.write(drawing, x, middle - 110, room, 240, "ink", Words.written(ask.metric, value), "start", true)
		Shapes.write(drawing, x, middle + 180, room, drawing.small, "muted", goal, "start", false)
	else
		Shapes.write(drawing, left, drawing.pad + Host.divide(across - text, 2) - 60, inside, text, "ink", Words.written(ask.metric, value),
			"center", true)
		Shapes.write(drawing, left, drawing.pad + Host.divide(across + text, 2), inside, drawing.small, "muted", goal, "center", false)
	end
end

--- What came the most often: a name, a bar, a count.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_ranking(drawing, ask, facts)
	local title = Host.text("widgets.ranking." .. ask.metric)
	Shapes.head(drawing, title, NO_TEXT)
	local room = drawing.room
	local top = drawing.top + 50
	local tall = 285
	local lines = Host.divide(drawing.h - drawing.pad - top + 40, tall)
	local most = 0
	local said = NO_TEXT
	local at = 0
	for _, rank in ipairs(facts.ranks) do
		if at < lines then
			if most == 0 then most = rank.count end
			local y = top + at * tall
			local count = Words.grouped(rank.count)
			local end_room = Host.divide(room, 4)
			Shapes.write(drawing, drawing.pad, y, room - end_room, drawing.small, "ink", rank.name, "start", false)
			Shapes.write(drawing, drawing.pad + room - end_room, y, end_room, drawing.small, "muted", count, "end", false)
			Shapes.box(drawing, drawing.pad, y + drawing.small + 40, room, 36, "track", 18)
			local wide = Host.divide(rank.count * room, most)
			if wide < 36 then wide = 36 end
			Shapes.box(drawing, drawing.pad, y + drawing.small + 40, wide, 36, "vivid", 18)
			if at > 0 then said = said .. ", " end
			said = said .. rank.name .. " " .. count
			at = at + 1
		end
	end
	if at == 0 then
		Shapes.write(drawing, drawing.pad, top, room, drawing.small, "muted", Host.text("widgets.nothing_yet"), "start", false)
		said = said .. Host.text("widgets.nothing_yet")
	end
	drawing.said = Words.said_list(title, said)
end

--- The keys tapped and the same keys held, as two parts of one bar.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_split(drawing, ask, facts)
	local all = Figures.sum(facts.days, ask.days - 1, 0)
	local whole = all.taps + all.holds
	local room = drawing.room
	Shapes.head(drawing, Host.text("widgets.split"), NO_TEXT)
	local taps = Words.fill(Host.text("widgets.tapped"), "n", Words.grouped(all.taps))
	local holds = Words.fill(Host.text("widgets.held"), "n", Words.grouped(all.holds))
	local y = drawing.top + 50
	Shapes.box(drawing, drawing.pad, y, room, 130, "track", 65)
	if whole > 0 then
		local wide = Host.divide(all.taps * room, whole)
		if wide > room - 130 then wide = room - 130 end
		if wide < 130 then wide = 130 end
		Shapes.box(drawing, drawing.pad, y, room, 130, "soft", 65)
		Shapes.box(drawing, drawing.pad, y, wide, 130, "series", 65)
	end
	local half = Host.divide(room, 2)
	Shapes.write(drawing, drawing.pad, y + 190, half, drawing.small, "ink", taps, "start", true)
	Shapes.write(drawing, drawing.pad + half, y + 190, room - half, drawing.small, "ink", holds, "end", false)
	drawing.said = Words.said_list(Host.text("widgets.split"), taps .. ", " .. holds)
end

--- The best this computer knows: a speed, a day, a run.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_records(drawing, ask, facts)
	Shapes.head(drawing, Host.text("widgets.records"), NO_TEXT)
	local room = drawing.room
	local count = #facts.days
	local top = drawing.top + 60
	local step = Host.divide(drawing.h - drawing.pad - top, 3)
	local names = {} --- @type list<string>
	local values = {} --- @type list<string>
	Host.add(names, Words.name("speed"))
	Host.add(values, Words.written("speed", Figures.largest(Figures.candidates(facts.days, count, "speed"))))
	Host.add(names, Words.name("words"))
	Host.add(values, Words.written("words", Figures.largest(Figures.series(facts.days, count, "words"))))
	Host.add(names, Host.text("widgets.run"))
	Host.add(values, Words.run_days(Figures.longest_run(facts.days, ask.metric, ask.goal)))
	local said = NO_TEXT
	for i = 1, 3 do
		if ask.columns > 2 then
			local wide = Host.divide(room, 3)
			local x = drawing.pad + (i - 1) * wide
			if i > 1 then Shapes.box(drawing, x - 60, top, 12, drawing.h - drawing.pad - top, "track", 6) end
			Shapes.write(drawing, x, top + 240, wide - 160, 360, "ink", Host.item(values, i), "start", true)
			Shapes.write(drawing, x, top + 680, wide - 160, drawing.small, "muted", Host.item(names, i), "start", false)
		else
			local y = top + (i - 1) * step
			Shapes.write(drawing, drawing.pad, y, room, drawing.small, "muted", Host.item(names, i), "start", false)
			Shapes.write(drawing, drawing.pad, y + drawing.small + 30, room, 200, "ink", Host.item(values, i), "start", true)
		end
		if i > 1 then said = said .. ", " end
		said = said .. Host.item(names, i) .. " " .. Host.item(values, i)
	end
	drawing.said = Words.said_list(Host.text("widgets.records"), said)
end

--- The speed of this moment, on a dial that goes up to one and a half times the goal.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
local function draw_dial(drawing, ask, facts)
	local across = drawing.h - drawing.pad - drawing.pad
	local thick = Host.divide(across, 9)
	local most = ask.goal + Host.divide(ask.goal, 2)
	local x = Host.divide(drawing.w - across, 2)
	Shapes.ring(drawing, x, drawing.pad, across, "track", thick, 225, 270)
	local sweep = 0
	if facts.live > 0 then sweep = Host.divide(facts.live * 270, most) end
	if sweep > 270 then sweep = 270 end
	Shapes.ring(drawing, x, drawing.pad, across, "vivid", thick, 225, sweep)
	local inside = Host.divide(across * 3, 5)
	local left = x + Host.divide(across - inside, 2)
	local text = Host.divide(across, 4)
	local top = drawing.pad + Host.divide(across - text, 2)
	Shapes.write(drawing, left, top - 40, inside, text, "ink", Words.written("speed", facts.live), "center", true)
	Shapes.write(drawing, left, top + text + 10, inside, drawing.small, "muted", Host.text("widgets.unit_speed"), "center", false)
	if facts.live == Figures.none() then
		drawing.said = Words.said_list(Host.text("widgets.live"), Host.text("widgets.nothing_yet"))
	else
		drawing.said = Words.said_list(Host.text("widgets.live"), Words.written("speed", facts.live))
	end
end




-- =====================================
-- =====================================
-- ======= 2/ A Widget =================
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
	local top = drawing.pad
	if ask.columns == 1 then text = Host.text("widgets.short_state." .. state) end
	if ask.rows > 1 then
		Shapes.head(drawing, title, NO_TEXT)
		top = drawing.top + 40
	end
	Shapes.note(drawing, drawing.pad, top, drawing.room, drawing.h - drawing.pad - top, "ink", text)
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
	if ask.form == "best" then return Host.text("widgets.best") end
	if ask.form == "compare" then return Host.text("widgets.compare") end
	if ask.form == "weekdays" then return Host.text("widgets.weekdays") end
	if ask.form == "dashboard" then return Words.period(1) end
	if ask.form == "keyboard" then return Host.text("widgets.keyboard") end
	if ask.form == "hands" then return Host.text("widgets.hands") end
	if ask.form == "layout" then return Host.text("widgets.layout") end
	return Words.name(ask.metric)
end

--- Draws a form that puts several figures side by side.
--- @param drawing Drawing
--- @param ask Ask
--- @param facts Facts
--- @return boolean Whether it is one.
local function draw_summary(drawing, ask, facts)
	if ask.form == "best" then
		Sums.best(drawing, ask, facts)
	elseif ask.form == "share" then
		Sums.share(drawing, ask, facts)
	elseif ask.form == "origin" then
		Sums.origin(drawing, ask, facts)
	elseif ask.form == "compare" then
		Sums.compare(drawing, ask, facts)
	elseif ask.form == "weekdays" then
		Sums.weekdays(drawing, ask, facts)
	elseif ask.form == "dashboard" then
		Sums.dashboard(drawing, ask, facts)
	elseif ask.form == "keyboard" then
		Keyboard.keyboard(drawing, ask, facts)
	elseif ask.form == "hands" then
		Keyboard.hands(drawing, ask, facts)
	elseif ask.form == "layout" then
		Keyboard.layout(drawing, ask, facts)
	else
		return false
	end
	return true
end

--- @param ask Ask
--- @param facts Facts
--- @return Drawing
function M.draw(ask, facts)
	local drawing = Shapes.fresh(ask.columns, ask.rows)
	if facts.state ~= "ok" then
		draw_reason(drawing, ask, M.title(ask), facts.state)
	elseif ask.form == "goal" then
		draw_goal(drawing, ask, facts)
	elseif ask.form == "run" then
		Charts.run(drawing, ask, facts)
	elseif ask.form == "bars" then
		Charts.bars(drawing, ask, facts)
	elseif ask.form == "curve" then
		Charts.curve(drawing, ask, facts)
	elseif ask.form == "calendar" then
		Charts.calendar(drawing, ask, facts)
	elseif ask.form == "hours" then
		Charts.hours(drawing, ask, facts)
	elseif ask.form == "ranking" then
		draw_ranking(drawing, ask, facts)
	elseif ask.form == "split" then
		draw_split(drawing, ask, facts)
	elseif ask.form == "records" then
		draw_records(drawing, ask, facts)
	elseif ask.form == "dial" then
		draw_dial(drawing, ask, facts)
	elseif not draw_summary(drawing, ask, facts) then
		Charts.figure(drawing, ask, facts)
	end
	if ask.mirrored then Shapes.mirror(drawing) end
	return drawing
end

return M
