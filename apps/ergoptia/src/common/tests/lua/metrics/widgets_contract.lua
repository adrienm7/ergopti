--- common/tests/lua/metrics/widgets_contract.lua

--- The engine of the desktop widgets answers every case of
--- common/tests/corpus/metrics/widget_vectors.json: the figures of the statistics, the
--- drawings, the widgets put, moved, resized and read from their file, and the page.
--- The AutoHotkey generated from the same Lua reads the same file.
local Json = require("core.text.engine.json")
local Host = require("metrics.engine.view.widgets.widget_host")
local Board = require("metrics.engine.view.widgets.widget_board")
local Catalogue = require("metrics.engine.view.widgets.widget_catalogue")
local Shapes = require("metrics.engine.view.widgets.widget_shapes")
local Facts = require("metrics.engine.view.widgets.widget_facts")
local Figures = require("metrics.engine.view.widgets.widget_figures")
local Owner = require("metrics.engine.view.widgets.widget_owner")
local Page = require("metrics.engine.view.widgets.widget_page")
local NativePath = require("core.fs.engine.native_path")
local shared = debug.getinfo(1, "S").source:gsub("^@", "")
for _ = 1, 4 do shared = assert(NativePath.dirname(shared)) end

local HEADER = "ergopti-widgets\t1\t0\t0\t1\n"
local PREFIX = "widgets."

local function read(path)
	local handle = assert(io.open(path, "rb"), "missing " .. path)
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Plays one step of a round of reads.
local function owner_answer(helpers, owner, step, every)
	if step.act == "due" then
		local needs = {}
		for i, need in ipairs(Owner.due(owner, step.now, step.typed, step.day, step.on, every)) do
			needs[i] = need.what .. ":" .. need.days
		end
		return table.concat(needs, " ")
	end
	if step.act == "took" then
		local answers = {}
		for i = 1, step.now do answers[i] = {} end
		Owner.took(owner, answers)
	elseif step.act == "page" then
		owner.has_page = step.now == 1
	elseif step.act == "share" then
		owner.is_shared = step.now == 1
	elseif step.act == "hide" then
		Board.set_all(owner.board, "hidden", tostring(step.now))
	else
		helpers.assert_eq(step.act, "refused")
		Owner.refused(owner)
	end
	return ""
end

--- A key as the text it stands for, with the names it fills.
local function text_of(document)
	return function(key)
		if key:sub(1, #PREFIX) ~= PREFIX then return (key:match("[^.]+$")) end
		local id = key:sub(#PREFIX + 1)
		if id == "thousand" then return "1 000" end
		local names = document.texts[id]
		return names and id .. "(" .. names:gsub("%w+", "{%0}") .. ")" or id
	end
end

local function screens_of(list)
	local out = {}
	for i, screen in ipairs(list) do
		out[i] = { name = screen.name, zoom = screen.zoom, area = { x = screen.x, y = screen.y, w = screen.w, h = screen.h } }
	end
	return out
end

local function stats_of(document)
	local stats = Facts.nothing()
	stats.state, stats.weekday, stats.live = "ok", document.weekday, document.live
	stats.letters = document.letters
	for _, need in ipairs({ { "days", 1 }, { "hours", 30 }, { "applications", 7 }, { "shortcuts", 7 }, { "words", 30 }, { "strokes", 30 } }) do
		Facts.take(stats, { what = need[1], days = need[2] }, document.rows[need[1]])
	end
	return stats
end

local function answer(board, step, screens)
	if step.act == "drag" then
		local widget = Board.find(board, step.id)
		local at = Board.moving(board, widget, tonumber(step.a), tonumber(step.b), screens)
		Board.dropped(widget, at, screens)
		return at.x .. "," .. at.y
	end
	if step.act == "stretch" then
		return tostring(Board.stretched(Board.find(board, step.id), tonumber(step.a), tonumber(step.b), screens))
	end
	return Page.act(board, step.act, step.id, step.a, step.b, screens)
end

-- What each test plays, from the vectors and the statistics they hold.
local PLAYS = {}

PLAYS["counts as the statistics windows do"] = function(helpers, document, stats)
	helpers.assert_true(#document.figures > 0 and #document.runs > 0)
	for _, case in ipairs(document.figures) do
		local name = case.metric .. " over " .. case.days
		helpers.assert_eq(Figures.value(Figures.sum(stats.days, case.days - 1, 0), case.metric), case.value, name)
		helpers.assert_eq(Figures.change(stats.days, case.days, case.metric), case.change, name .. ", compared")
	end
	helpers.assert_true(#document.weekdays > 0)
	for _, case in ipairs(document.weekdays) do
		helpers.assert_eq(table.concat(Figures.by_weekday(stats.days, case.days, case.metric, stats.weekday), " "), case.averages)
	end
	helpers.assert_true(#document.records > 0)
	for _, case in ipairs(document.records) do
		local values = Figures.candidates(stats.days, case.days, case.metric)
		helpers.assert_eq(Figures.largest(values), case.value, case.metric .. ", its record")
		helpers.assert_eq(#values - Figures.place_of_largest(values), case.back, case.metric .. ", when")
	end
	for _, case in ipairs(document.runs) do
		helpers.assert_eq(Figures.run(stats.days, case.metric, case.goal), case.run)
		helpers.assert_eq(Figures.longest_run(stats.days, case.metric, case.goal), case.longest)
	end
end

PLAYS["draws every form"] = function(helpers, document, stats)
	helpers.assert_true(#document.drawings > 0)
	for _, case in ipairs(document.drawings) do
		stats.state = case.state
		local widget = Board.read(HEADER .. case.widget .. "\n").widgets[1]
		helpers.assert_eq(Shapes.json(Board.drawing(widget, stats, case.mirrored)), case.drawing, case.widget)
	end
end

PLAYS["draws the widgets of the first screens"] = function(helpers, document)
	helpers.assert_true(#document.examples.drawings > 0)
	local stats = Facts.nothing()
	stats.state, stats.weekday = "ok", document.weekday
	Facts.take(stats, { what = "days", days = 1 }, document.examples.days)
	for _, case in ipairs(document.examples.drawings) do
		local widget = Board.read(HEADER .. case.widget .. "\n").widgets[1]
		helpers.assert_eq(Shapes.json(Board.drawing(widget, stats, false)), case.drawing, case.name)
	end
end

PLAYS["puts, moves, resizes and keeps the widgets"] = function(helpers, document, stats)
	helpers.assert_true(#document.desks > 0)
	for _, desk in ipairs(document.desks) do
		local board, screens = Board.read(desk.start), screens_of(desk.screens)
		for i, step in ipairs(desk.steps) do
			helpers.assert_eq(answer(board, step, screens), step.answer, desk.name .. ", step " .. i)
		end
		helpers.assert_eq(Board.text(board), desk.text, desk.name)
		helpers.assert_eq(#board.widgets, #desk.areas, desk.name)
		for i, widget in ipairs(board.widgets) do
			local at = Board.area(widget, screens)
			helpers.assert_eq(table.concat({ at.x, at.y, at.w, at.h }, ","), desk.areas[i], desk.name)
		end
		local needs = {}
		for i, need in ipairs(Board.needs(board)) do needs[i] = need.what .. ":" .. need.days end
		helpers.assert_eq(table.concat(needs, " "), desk.needs, desk.name)
		helpers.assert_eq(Board.shows(board, "live"), desk.is_live, desk.name)
	end
end

PLAYS["reads only when it is time to"] = function(helpers, document, stats)
	helpers.assert_true(#document.rounds > 0)
	for _, round in ipairs(document.rounds) do
		local owner = Owner.fresh(round.start)
		for i, step in ipairs(round.steps) do
			local name = round.name .. ", step " .. i
			helpers.assert_eq(owner_answer(helpers, owner, step, round.every), step.answer, name)
			helpers.assert_eq(owner.stats.state, step.state, name)
			helpers.assert_eq(Owner.is_shown(owner), step.shown, name)
		end
	end
end

PLAYS["tells the page everything as JSON"] = function(helpers, document, stats)
	local state = Page.state(Board.read(document.page.file), stats, false, "token", "changed")
	helpers.assert_eq(state, document.page.state)
	local decoded = Json.decode(state)
	helpers.assert_eq(#decoded.kinds, #Catalogue.kinds())
	helpers.assert_eq(decoded.widgets[1].size, "2x2")
end

PLAYS["never adds a widget past the most, nor shows a typed word unasked"] = function(helpers, document, stats)
	local board = Board.empty()
	local screens = { { name = "A", zoom = 100, area = { x = 0, y = 0, w = 1000, h = 700 } } }
	for _ = 1, Catalogue.most() do helpers.assert_eq(Page.act(board, "add", 0, "speed", "", screens), "added") end
	helpers.assert_eq(Page.act(board, "add", 0, "speed", "", screens), "full")
	for _, kind in ipairs(Catalogue.kinds()) do
		helpers.assert_eq(kind.private, kind.needs == "words", kind.id)
	end
end

-- The tests in the order they are written above.
local ORDER = {
	"counts as the statistics windows do",
	"draws every form",
	"draws the widgets of the first screens",
	"puts, moves, resizes and keeps the widgets",
	"reads only when it is time to",
	"tells the page everything as JSON",
	"never adds a widget past the most, nor shows a typed word unasked",
}

return function(helpers)
	local document = assert(Json.decode(read(shared .. "/tests/corpus/metrics/widget_vectors.json")))
	helpers.describe("the engine of the desktop widgets", function()
		for _, name in ipairs(ORDER) do
			helpers.it(name, function()
				-- The texts are their keys during the test, and nobody's afterwards.
				Host.set_texts(text_of(document))
				Host.set_system(function(stored) return "<" .. stored .. ">" end, function(stored) return "[" .. stored .. "]" end)
				local passed, failure = pcall(PLAYS[name], helpers, document, stats_of(document))
				Host.set_texts(nil)
				Host.set_system(nil, nil)
				if not passed then error(failure, 0) end
			end)
		end
	end)
end
