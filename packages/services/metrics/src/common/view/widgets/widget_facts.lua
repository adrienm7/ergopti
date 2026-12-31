--- common/metrics/engine/view/widgets/widget_facts.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, What Is Read For Them
--- DESCRIPTION:
--- Which reads of the statistics the widgets on the desktop need, and what their rows
--- become. Each system only runs the queries widget.* of queries.sql and hands the
--- rows over. Written in the small shared Lua: codegen-widgets.cjs turns it into
--- AutoHotkey for Windows.
---
--- FEATURES & RATIONALE:
--- 1. Nothing is read that no widget shows: a desktop without a list of applications
---    never asks for one.
--- 2. A row is a list of texts in the order of columns(), so a missing or an odd value
---    is refused here, once, and never becomes a figure.
--- ==============================================================================

local Host = require("metrics.engine.view.widgets.widget_host")
local Figures = require("metrics.engine.view.widgets.widget_figures")

local M = {}

-- The longest period and the one before it, which it is compared with.
local HISTORY_DAYS = 730
local HOURS = 24

--- A read: a query widget.<what> over some days.
--- @class Need
--- @field what string
--- @field days integer

--- Everything read for the widgets.
--- @class Stats
--- @field state string "loading", "ok", "off" or "unreadable".
--- @field weekday integer Today: 1 is Monday.
--- @field live integer
--- @field letters list<string> « KeyA a » for each key whose letter is known.
--- @field days list<Day>
--- @field hours map<string, list<integer>> By number of days.
--- @field ranks map<string, list<Rank>> By what is read and number of days.

--- @return Stats
function M.nothing()
	local days = {} --- @type list<Day>
	local hours = {} --- @type map<string, list<integer>>
	local ranks = {} --- @type map<string, list<Rank>>
	local letters = {} --- @type list<string>
	local stats = { state = "loading", weekday = 1, live = Figures.none(), letters = letters, days = days, hours = hours, ranks = ranks } --- @type Stats
	return stats
end

--- Whether there is something to show, or why there is not.
--- @param stats Stats
--- @return string
function M.state(stats)
	return stats.state
end

--- The columns of a query, in the order of a row.
--- @param what string
--- @return string
function M.columns(what)
	if what == "days" then
		return "back,keys,errors,typing,time,credited,produced,replaced,expansions,shortcuts,taps,holds,suggested"
	end
	if what == "hours" then return "hour,count" end
	return "name,count"
end

--- The query of a read as one that answers a single text, so every system reads the rows
--- the same way: a JSON list of rows, each a list of texts.
--- @param what string
--- @param sql string The query widget.<what>.
--- @return string
function M.statement(what, sql)
	local cells = {} --- @type list<string>
	for _, column in ipairs(Host.split(M.columns(what), ",")) do Host.add(cells, "CAST(" .. column .. " AS TEXT)") end
	return "SELECT json_group_array(json_array(" .. Host.join(cells, ",") .. ")) AS answer FROM ("
		.. Host.item(Host.split(sql, ";"), 1) .. ");"
end

--- Adds a read to a list that does not have it.
--- @param needs list<Need>
--- @param what string
--- @param days integer
function M.need(needs, what, days)
	if what == "live" or what == "letters" then return end
	local span = days
	if what == "days" then span = HISTORY_DAYS end
	for _, known in ipairs(needs) do
		if known.what == what and known.days == span then return end
	end
	local made = { what = what, days = span } --- @type Need
	Host.add(needs, made)
end

--- One number of a row; what is no number counts for nothing.
--- @param row list<string>
--- @param at integer
--- @return integer
local function number_of(row, at)
	if at > #row then return 0 end
	local value = Host.to_number(Host.item(row, at))
	if value < 0 then return 0 end
	return value
end

--- @param rows list<list<string>>
--- @return list<Day> One for each day, the oldest first, those without a row empty.
local function days_of(rows)
	local days = {} --- @type list<Day>
	for i = 1, HISTORY_DAYS do Host.add(days, Figures.nothing()) end
	for _, row in ipairs(rows) do
		local back = Host.to_number(Host.item(row, 1))
		if back >= 0 and back < HISTORY_DAYS then
			local day = Host.item(days, HISTORY_DAYS - back)
			day.keys = number_of(row, 2)
			day.errors = number_of(row, 3)
			day.typing = number_of(row, 4)
			day.time = number_of(row, 5)
			day.credited = number_of(row, 6)
			day.produced = number_of(row, 7)
			day.replaced = number_of(row, 8)
			day.expansions = number_of(row, 9)
			day.shortcuts = number_of(row, 10)
			day.taps = number_of(row, 11)
			day.holds = number_of(row, 12)
			day.suggested = number_of(row, 13)
		end
	end
	return days
end

--- @param rows list<list<string>>
--- @return list<integer>
local function hours_of(rows)
	local hours = {} --- @type list<integer>
	for hour = 0, HOURS - 1 do
		local count = 0
		for _, row in ipairs(rows) do
			if Host.to_number(Host.item(row, 1)) == hour then count = count + number_of(row, 2) end
		end
		Host.add(hours, count)
	end
	return hours
end

--- @param what string
--- @param rows list<list<string>>
--- @return list<Rank>
local function ranks_of(what, rows)
	local ranks = {} --- @type list<Rank>
	for _, row in ipairs(rows) do
		local made = { name = Host.item(row, 1), count = number_of(row, 2) } --- @type Rank
		if what == "shortcuts" then made.name = Host.shortcut(made.name) end
		if what == "applications" then made.name = Host.application(made.name) end
		if made.count > 0 and made.name ~= "" then Host.add(ranks, made) end
	end
	return ranks
end

--- Where the ranks of a read are kept.
--- @param what string
--- @param days integer
--- @return string
local function key_of(what, days)
	return what .. ":" .. Host.digits(days)
end

--- Keeps the rows of a read.
--- @param stats Stats
--- @param need Need
--- @param rows list<list<string>>
function M.take(stats, need, rows)
	if need.what == "days" then
		stats.days = days_of(rows)
	elseif need.what == "hours" then
		stats.hours[Host.digits(need.days)] = hours_of(rows)
	else
		stats.ranks[key_of(need.what, need.days)] = ranks_of(need.what, rows)
	end
end

--- What one widget is drawn from.
--- @param stats Stats
--- @param what string
--- @param days integer
--- @return Facts
function M.facts(stats, what, days)
	local hours = stats.hours[Host.digits(days)]
	local ranks = stats.ranks[key_of(what, days)]
	local state = stats.state
	if state == "ok" then
		if what == "hours" and hours == nil then state = "loading" end
		if what == "days" and #stats.days == 0 then state = "loading" end
		if what ~= "hours" and what ~= "days" and what ~= "live" and ranks == nil then state = "loading" end
	end
	-- The letters of the keys are no statistics: they are shown while those are off.
	if what == "letters" then state = "ok" end
	if hours == nil then hours = {} end
	if ranks == nil then ranks = {} end
	local made = { state = state, weekday = stats.weekday, days = stats.days, hours = hours, ranks = ranks, live = stats.live,
		letters = stats.letters } --- @type Facts
	return made
end

return M
