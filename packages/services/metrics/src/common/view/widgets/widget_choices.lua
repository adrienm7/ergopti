--- common/metrics/engine/view/widgets/widget_choices.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, What Is Asked Of One
--- DESCRIPTION:
--- A widget of the desktop and each of its choices. Written in the small shared Lua:
--- codegen-widgets.cjs turns it into AutoHotkey for Windows.
---
--- FEATURES & RATIONALE:
--- 1. A choice is taken only when the catalogue offers it, wherever it comes from: the
---    page, the file, a mouse.
--- ==============================================================================

local Host = require("metrics.engine.view.widgets.widget_host")
local Catalogue = require("metrics.engine.view.widgets.widget_catalogue")
local Places = require("metrics.engine.view.widgets.widget_places")

local M = {}

local YES = "1"
local NO = "0"
local PERCENT = 100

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

--- The whole of what is told in percent.
--- @return integer
function M.full()
	return PERCENT
end

--- Whether a text is a yes or a no of the file and of the page.
--- @param value string
--- @return boolean
function M.is_flag(value)
	return value == YES or value == NO
end

--- @param value string
--- @return boolean
function M.is_yes(value)
	return value == YES
end

--- @param value boolean
--- @return string
function M.flag(value)
	if value then return YES end
	return NO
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

--- The kind of that id, or nil.
--- @param id string
--- @return Kind?
function M.kind(id)
	for _, kind in ipairs(Catalogue.kinds()) do
		if kind.id == id then return kind end
	end
	return nil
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

--- What the catalogue offers of a choice that is a number; nothing for any other.
--- @param widget Widget
--- @param field string
--- @return list<integer>
local function offered(widget, field)
	if field == "days" then return Catalogue.periods() end
	if field == "goal" then return Catalogue.goals(widget.metric) end
	if field == "scale" then return Catalogue.scales() end
	if field == "opacity" then return Catalogue.opacities() end
	local none = {} --- @type list<integer>
	return none
end

--- @param widget Widget
--- @param field string
--- @param amount integer
--- @return boolean
local function set_number(widget, field, amount)
	if not has_number(offered(widget, field), amount) then return false end
	if field == "days" then
		widget.days = amount
	elseif field == "goal" then
		widget.goal = amount
	elseif field == "scale" then
		widget.scale = amount
	else
		widget.opacity = amount
	end
	return true
end

--- Gives a widget a size its kind comes in.
--- @param widget Widget
--- @param columns integer
--- @param rows integer
--- @return boolean
function M.resize(widget, columns, rows)
	local kind = M.kind(widget.kind)
	if kind == nil then return false end
	for _, size in ipairs(kind.sizes) do
		if size.columns == columns and size.rows == rows then
			widget.columns = columns
			widget.rows = rows
			return true
		end
	end
	return false
end

--- Changes one choice of a widget; one the catalogue does not offer leaves it as it is.
--- @param widget Widget
--- @param field string
--- @param value string
--- @return boolean Whether the catalogue offers it.
function M.set(widget, field, value)
	local kind = M.kind(widget.kind)
	if kind == nil then return false end
	if field == "metric" and has_text(kind.metrics, value) then
		widget.metric = value
		widget.goal = Catalogue.goal(value)
		return true
	end
	if field == "size" then
		local size = Host.split(value, "x")
		return #size == 2 and M.resize(widget, Host.to_number(Host.item(size, 1)), Host.to_number(Host.item(size, 2)))
	end
	if field == "hue" and has_text(Catalogue.hues(), value) then
		widget.hue = value
		return true
	end
	if field == "above" and M.is_flag(value) then
		widget.above = value == YES
		return true
	end
	return set_number(widget, field, Host.to_number(value))
end

return M
