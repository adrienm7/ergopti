--- common/metrics/engine/view/widgets/widget_page.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Their Page
--- DESCRIPTION:
--- What the page of the widgets (common/ui/widgets) is told and what it may ask: the
--- gallery, the widgets of the desktop with their choices, and their drawings. Written
--- in the small shared Lua: codegen-widgets.cjs turns it into AutoHotkey for Windows.
---
--- FEATURES & RATIONALE:
--- 1. The answer is JSON text, built here, so the three systems say the same thing to
---    the same page.
--- 2. The page gets drawings, never the statistics.
--- ==============================================================================

local Host = require("metrics.engine.view.widgets.widget_host")
local Shapes = require("metrics.engine.view.widgets.widget_shapes")
local Board = require("metrics.engine.view.widgets.widget_board")
local Catalogue = require("metrics.engine.view.widgets.widget_catalogue")
local Choices = require("metrics.engine.view.widgets.widget_choices")
local Facts = require("metrics.engine.view.widgets.widget_facts")

local M = {}

local COMMA = ","
local MARKS = "••••••"
local MARKED = 5
-- The drawings that show a period, and those that show a goal of the day: the others
-- have no such setting.
local OF_DAYS = "figure bars curve hours ranking split best share origin compare weekdays keyboard hands"
local OF_GOAL = "goal run bars records dial dashboard"

--- @param parts list<string>
--- @return string
local function array_of(parts)
	return "[" .. Host.join(parts, COMMA) .. "]"
end

--- @param numbers list<integer>
--- @return string
local function numbers_of(numbers)
	local parts = {} --- @type list<string>
	for _, value in ipairs(numbers) do Host.add(parts, Host.digits(value)) end
	return array_of(parts)
end

--- @param texts list<string>
--- @return string
local function texts_of(texts)
	local parts = {} --- @type list<string>
	for _, value in ipairs(texts) do Host.add(parts, Host.quote(value)) end
	return array_of(parts)
end

--- @param value boolean
--- @return string
local function boolean_of(value)
	if value then return "true" end
	return "false"
end

--- @param name string
--- @param value string
--- @return string
local function pair(name, value)
	return Host.quote(name) .. ":" .. value
end

--- The drawing of a widget and its colors in the two appearances a page can take.
--- @param widget Widget
--- @param stats Stats
--- @param mirrored boolean
--- @return string
local function picture(widget, stats, mirrored)
	return pair("drawing", Shapes.json(Board.drawing(widget, stats, mirrored))) .. COMMA
		.. pair("light", Catalogue.palette_text(Board.colors(widget, "light"))) .. COMMA
		.. pair("dark", Catalogue.palette_text(Board.colors(widget, "dark"))) .. COMMA
		.. pair("contrast", Catalogue.palette_text(Board.colors(widget, "contrast"))) .. COMMA
		.. pair("ground", "{" .. pair("light", Host.digits(Board.ground(widget, "light"))) .. COMMA
			.. pair("dark", Host.digits(Board.ground(widget, "dark"))) .. COMMA
			.. pair("contrast", Host.digits(Board.ground(widget, "contrast"))) .. "}")
end

--- @param form string
--- @param forms string
--- @return string
local function is_among(form, forms)
	for _, one in ipairs(Host.split(forms, " ")) do
		if one == form then return "true" end
	end
	return "false"
end

--- @param kind Kind
--- @param stats Stats
--- @param mirrored boolean
--- @return string
local function kind_text(kind, stats, mirrored)
	local sizes = {} --- @type list<string>
	for _, size in ipairs(kind.sizes) do
		Host.add(sizes, Host.quote(Host.digits(size.columns) .. "x" .. Host.digits(size.rows)))
	end
	return "{" .. pair("id", Host.quote(kind.id)) .. COMMA .. pair("has_days", is_among(kind.form, OF_DAYS)) .. COMMA
		.. pair("has_goal", is_among(kind.form, OF_GOAL)) .. COMMA
		.. pair("metrics", texts_of(kind.metrics)) .. COMMA .. pair("sizes", array_of(sizes)) .. COMMA
		.. pair("private", boolean_of(kind.private)) .. COMMA
		.. pair("needs_statistics", boolean_of(kind.needs ~= "letters")) .. COMMA .. picture(Choices.fresh(kind, 0), stats, mirrored) .. "}"
end

--- @param widget Widget
--- @param stats Stats
--- @param mirrored boolean
--- @return string
local function widget_text(widget, stats, mirrored)
	return "{" .. pair("id", Host.digits(widget.id)) .. COMMA .. pair("kind", Host.quote(widget.kind)) .. COMMA
		.. pair("metric", Host.quote(widget.metric)) .. COMMA
		.. pair("size", Host.quote(Host.digits(widget.columns) .. "x" .. Host.digits(widget.rows))) .. COMMA
		.. pair("days", Host.digits(widget.days)) .. COMMA .. pair("goal", Host.digits(widget.goal)) .. COMMA
		.. pair("goals", numbers_of(Catalogue.goals(widget.metric))) .. COMMA .. pair("hue", Host.quote(widget.hue)) .. COMMA
		.. pair("scale", Host.digits(widget.scale)) .. COMMA .. pair("opacity", Host.digits(widget.opacity)) .. COMMA
		.. pair("above", boolean_of(widget.above)) .. COMMA .. picture(widget, stats, mirrored) .. "}"
end

--- What the gallery shows a private kind with: marks, since its words are read only for
--- a widget the user added.
--- @param kind Kind
--- @param stats Stats
--- @return Stats
local function sample(kind, stats)
	local rows = {} --- @type list<list<string>>
	for i = 1, MARKED do
		local row = {} --- @type list<string>
		Host.add(row, MARKS)
		Host.add(row, Host.digits(MARKED + 1 - i))
		Host.add(rows, row)
	end
	local made = Facts.nothing()
	made.state = stats.state
	made.weekday = stats.weekday
	local need = { what = kind.needs, days = kind.days } --- @type Need
	Facts.take(made, need, rows)
	return made
end

--- Everything the page draws.
--- @param board Board
--- @param stats Stats
--- @param mirrored boolean
--- @param session string The token the page sends back.
--- @param notice string What just happened, "" for nothing.
--- @return string
function M.state(board, stats, mirrored, session, notice)
	local kinds = {} --- @type list<string>
	for _, kind in ipairs(Catalogue.kinds()) do
		local shown = stats
		if kind.private then shown = sample(kind, stats) end
		Host.add(kinds, kind_text(kind, shown, mirrored))
	end
	local widgets = {} --- @type list<string>
	for _, widget in ipairs(board.widgets) do Host.add(widgets, widget_text(widget, stats, mirrored)) end
	return "{" .. pair("session", Host.quote(session)) .. COMMA .. pair("notice", Host.quote(notice)) .. COMMA
		.. pair("state", Host.quote(Facts.state(stats))) .. COMMA .. pair("hidden", boolean_of(board.hidden)) .. COMMA
		.. pair("locked", boolean_of(board.locked)) .. COMMA .. pair("discreet", boolean_of(board.discreet)) .. COMMA
		.. pair("is_full", boolean_of(#board.widgets >= Catalogue.most())) .. COMMA
		.. pair("periods", numbers_of(Catalogue.periods())) .. COMMA .. pair("scales", numbers_of(Catalogue.scales())) .. COMMA
		.. pair("opacities", numbers_of(Catalogue.opacities())) .. COMMA .. pair("hues", texts_of(Catalogue.hues())) .. COMMA
		.. pair("kinds", array_of(kinds)) .. COMMA .. pair("widgets", array_of(widgets)) .. "}"
end

--- Carries out what the page asked.
--- @param board Board
--- @param action string "add", "remove", "set", "move" or "all".
--- @param id integer The widget's, 0 without one.
--- @param field string What to change, or the kind to add.
--- @param value string
--- @param screens list<Screen>
--- @return string "added", "removed", "changed", "full", or "" when nothing was done.
function M.act(board, action, id, field, value, screens)
	if action == "add" then
		if Choices.kind(field) == nil then return "" end
		if Board.add(board, field, screens) == 0 then return "full" end
		return "added"
	end
	if action == "all" then
		if Board.set_all(board, field, value) then return "changed" end
		return ""
	end
	if action == "remove" then
		if Board.remove(board, id) then return "removed" end
		return ""
	end
	local widget = Board.find(board, id)
	if widget == nil then return "" end
	if action == "set" and Choices.set(widget, field, value) then return "changed" end
	if action == "move" and Board.step(widget, field, screens) then return "changed" end
	return ""
end

return M
