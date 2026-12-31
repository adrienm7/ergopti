--- common/metrics/engine/view/widgets/widget_words.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Their Words
--- DESCRIPTION:
--- The figures and the sentences of the widgets, in the language of the interface. Written
--- in the small shared Lua: codegen-widgets.cjs turns it into AutoHotkey for Windows.
---
--- FEATURES & RATIONALE:
--- 1. Every text comes from the locales, the separator of thousands included.
--- 2. The sentences say what the pictures show, for a screen reader.
--- ==============================================================================

local Host = require("metrics.engine.view.widgets.widget_host")
local Figures = require("metrics.engine.view.widgets.widget_figures")

local M = {}

local NO_TEXT = ""

--- @param count integer
--- @return string
function M.grouped(count)
	return Host.grouped(count, Host.text("widgets.thousand"))
end

--- @param text string
--- @param name string
--- @param value string
--- @return string
function M.fill(text, name, value)
	local values = {} --- @type list<string>
	Host.add(values, name)
	Host.add(values, value)
	return Host.fill(text, values)
end

--- @param count integer
--- @return string
function M.run_days(count)
	if count == 1 then return Host.text("widgets.run_day") end
	return M.fill(Host.text("widgets.run_days"), "n", M.grouped(count))
end

--- A figure as it is written: « 2 h 08 » for a time, « 96 % » for a share.
--- @param metric string
--- @param value integer
--- @return string
function M.written(metric, value)
	if value == Figures.none() then return "–" end
	if metric == "clean" then return M.fill(Host.text("widgets.percent"), "n", Host.digits(value)) end
	if metric == "time" then
		if value < 60 then return M.fill(Host.text("widgets.minutes"), "n", Host.digits(value)) end
		local hours = Host.divide(value, 60)
		if hours * 60 == value then return M.fill(Host.text("widgets.whole_hours"), "h", M.grouped(hours)) end
		local minutes = Host.digits(value - hours * 60)
		if value - hours * 60 < 10 then minutes = "0" .. minutes end
		return M.fill(M.fill(Host.text("widgets.hours"), "h", M.grouped(hours)), "m", minutes)
	end
	return M.grouped(value)
end

--- @param metric string
--- @return string
function M.name(metric)
	return Host.text("widgets.metric." .. metric)
end

--- @param days integer
--- @return string
function M.period(days)
	return Host.text("widgets.period." .. Host.digits(days))
end

--- How the figure moved: « +12 % », nothing when it did not.
--- @param change integer
--- @return string
function M.moved(change)
	if change == 0 then return NO_TEXT end
	if change > 0 then return "▲ " .. M.fill(Host.text("widgets.percent"), "n", Host.digits(change)) end
	return "▼ " .. M.fill(Host.text("widgets.percent"), "n", Host.digits(0 - change))
end

--- « Records: speed 82, words 2 400. »
--- @param name string
--- @param list string
--- @return string
function M.said_list(name, list)
	local values = {} --- @type list<string>
	Host.add(values, "name")
	Host.add(values, name)
	Host.add(values, "list")
	Host.add(values, list)
	return Host.fill(Host.text("widgets.said_list"), values)
end

--- « Words typed. Today: 1 240. »
--- @param metric string
--- @param days integer The period.
--- @param value integer
--- @return string
function M.said_figure(metric, days, value)
	local values = {} --- @type list<string>
	Host.add(values, "name")
	Host.add(values, M.name(metric))
	Host.add(values, "period")
	Host.add(values, M.period(days))
	Host.add(values, "value")
	if value == Figures.none() then
		Host.add(values, Host.text("widgets.nothing_yet"))
	else
		Host.add(values, M.written(metric, value))
	end
	return Host.fill(Host.text("widgets.said_figure"), values)
end

return M
