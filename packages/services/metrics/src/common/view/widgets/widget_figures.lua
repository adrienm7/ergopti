--- common/metrics/engine/view/widgets/widget_figures.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, Their Figures
--- DESCRIPTION:
--- What a widget says of the stored statistics: the figure of a period, how it
--- compares with the period before, a run of days that reached the goal. Written in
--- the small shared Lua: codegen-widgets.cjs turns it into AutoHotkey for Windows,
--- and every system replays widget_vectors.json.
---
--- FEATURES & RATIONALE:
--- 1. The definitions are those of the statistics windows and of the phones: a word
---    is five characters, a long pause is no typing time, and the text a hotstring or
---    a suggestion wrote counts less the keys it took the place of.
--- 2. Whole numbers only, a half rounded up, so the systems never round differently. A
---    part of a goal is rounded down: 100 % is only said once it is reached.
--- 3. A day nothing was typed is a zero, and no figure at all is none(): a widget never
---    shows a speed of 0 for a day without typing.
--- ==============================================================================

local Catalogue = require("metrics.engine.view.widgets.widget_catalogue")
local Host = require("metrics.engine.view.widgets.widget_host")

local M = {}

-- Words per minute from characters and milliseconds: 60000 ms over 5 characters a word.
local SPEED_FACTOR = 12000
local WORD_LENGTH = 5
local PERCENT = 100
local WEEK = 7

--- What one day, or several, add up to, all applications together.
--- @class Day
--- @field keys integer The characters typed by hand.
--- @field errors integer The presses of the key that erases.
--- @field typing integer The milliseconds between two keys, without the long pauses.
--- @field time integer The same without those spent on the triggers of what was written for the user: the speed's.
--- @field credited integer The characters those milliseconds went to.
--- @field produced integer The characters a hotstring or a suggestion wrote.
--- @field replaced integer The characters those took the place of.
--- @field suggested integer Of what was produced, less what it replaced, the part of the suggestions.
--- @field expansions integer
--- @field shortcuts integer
--- @field taps integer The keys tapped among those that do something else when held.
--- @field holds integer The same keys, held.

--- A name and how often it came: an application, a shortcut.
--- @class Rank
--- @field name string
--- @field count integer

--- What the statistics say.
--- @class Facts
--- @field state string "ok", "off", "loading" or "unreadable".
--- @field weekday integer Today: 1 is Monday.
--- @field days list<Day> The oldest first, today last.
--- @field hours list<integer> The characters of each hour of the period, from midnight.
--- @field ranks list<Rank> The most frequent first.
--- @field live integer The speed of this moment, none() when nobody types.
--- @field letters list<string> « KeyA a » for each key whose letter is known.

--- A figure that does not exist, such as the speed of an empty day.
--- @return integer
function M.none()
	return 0 - 1
end

--- A day, or a sum, with nothing in it.
--- @return Day
function M.nothing()
	local day = { keys = 0, errors = 0, typing = 0, time = 0, credited = 0, produced = 0, replaced = 0, suggested = 0, expansions = 0, shortcuts = 0,
		taps = 0, holds = 0 } --- @type Day
	return day
end

--- @param all Day
--- @param day Day
function M.add(all, day)
	all.keys = all.keys + day.keys
	all.errors = all.errors + day.errors
	all.typing = all.typing + day.typing
	all.time = all.time + day.time
	all.credited = all.credited + day.credited
	all.produced = all.produced + day.produced
	all.replaced = all.replaced + day.replaced
	all.suggested = all.suggested + day.suggested
	all.expansions = all.expansions + day.expansions
	all.shortcuts = all.shortcuts + day.shortcuts
	all.taps = all.taps + day.taps
	all.holds = all.holds + day.holds
end

--- The characters nobody had to type.
--- @param day Day
--- @return integer
local function saved(day)
	if day.produced > day.replaced then return day.produced - day.replaced end
	return 0
end

--- A division whose half rounds up.
--- @param amount integer Never below 0.
--- @param by integer
--- @return integer
local function rounded(amount, by)
	return Host.divide(amount + amount + by, by + by)
end

--- The words of a day: what an erasing key took back is no text, nor is the key itself.
--- @param day Day
--- @return integer
local function words_of(day)
	local text = day.keys - day.errors - day.errors + day.produced - day.replaced
	if text <= 0 then return 0 end
	return rounded(text, WORD_LENGTH)
end

--- A part of a whole, in percent; none() of nothing.
--- @param part integer
--- @param whole integer
--- @return integer
function M.share(part, whole)
	if whole <= 0 then return M.none() end
	if part <= 0 then return 0 end
	return Host.divide(part * PERCENT, whole)
end

--- One figure of a day or of a sum.
--- @param day Day
--- @param metric string An id of [metric] in widgets.toml.
--- @return integer
function M.value(day, metric)
	if metric == "speed" then
		if day.time <= 0 then return M.none() end
		return rounded((day.credited + saved(day)) * SPEED_FACTOR, day.time)
	end
	if metric == "words" then return words_of(day) end
	if metric == "typed" then
		if day.keys > 0 then return 1 end
		return 0
	end
	if metric == "clean" then
		if day.keys <= 0 then return M.none() end
		if day.errors >= day.keys then return 0 end
		return PERCENT - rounded(day.errors * PERCENT, day.keys)
	end
	if metric == "time" then return rounded(day.typing, SPEED_FACTOR * WORD_LENGTH) end
	if metric == "saved" then return saved(day) end
	if metric == "expansions" then return day.expansions end
	if metric == "shortcuts" then return day.shortcuts end
	if metric == "taps" then return day.taps end
	if metric == "holds" then return day.holds end
	return day.keys
end

--- What some days add up to.
--- @param days list<Day> The oldest first, today last.
--- @param from integer How many days before today the first one is.
--- @param to integer How many days before today the last one is.
--- @return Day
function M.sum(days, from, to)
	local all = M.nothing()
	for i = #days - from, #days - to do
		if i >= 1 then M.add(all, Host.item(days, i)) end
	end
	return all
end

--- The figure of each of the last days, none() where there is none.
--- @param days list<Day>
--- @param count integer
--- @param metric string
--- @return list<integer>
function M.series(days, count, metric)
	local out = {} --- @type list<integer>
	for back = 1 - count, 0 do
		local at = #days + back
		if at >= 1 then
			Host.add(out, M.value(Host.item(days, at), metric))
		else
			Host.add(out, M.none())
		end
	end
	return out
end

--- The figures a record is chosen among: a few keys typed fast make no record of speed.
--- @param days list<Day>
--- @param count integer
--- @param metric string
--- @return list<integer>
function M.candidates(days, count, metric)
	local out = M.series(days, count, metric)
	if metric ~= "speed" then return out end
	local kept = {} --- @type list<integer>
	for i = 1, count do
		local at = #days - count + i
		if at >= 1 and Host.item(days, at).typing >= Catalogue.record_ms() then
			Host.add(kept, Host.item(out, i))
		else
			Host.add(kept, M.none())
		end
	end
	return kept
end

--- Whether something was typed on one of the first days, as many as given.
--- @param days list<Day>
--- @param first integer
--- @return boolean
local function began_by(days, first)
	for i = 1, first do
		if i <= #days and Host.item(days, i).keys > 0 then return true end
	end
	return false
end

--- How a period compares with the one before it, in percent. Nothing is said of a period
--- the statistics only began in: it would seem a leap.
--- @param days list<Day>
--- @param count integer The days of the period.
--- @param metric string
--- @return integer Positive when it rose; 0 when it did not move or nothing can be said.
function M.change(days, count, metric)
	if not began_by(days, #days - count - count + 1) then return 0 end
	local now = M.value(M.sum(days, count - 1, 0), metric)
	local before = M.value(M.sum(days, count + count - 1, count), metric)
	if before <= 0 or now < 0 then return 0 end
	if now >= before then return rounded((now - before) * PERCENT, before) end
	return 0 - rounded((before - now) * PERCENT, before)
end

--- The days in a row, up to today, that reached the goal. Today counts once it did, and breaks nothing before.
--- @param days list<Day>
--- @param metric string
--- @param goal integer
--- @return integer
function M.run(days, metric, goal)
	local count = 0
	local at = #days
	if at >= 1 and M.value(Host.item(days, at), metric) < goal then at = at - 1 end
	while at >= 1 do
		if M.value(Host.item(days, at), metric) < goal then break end
		count = count + 1
		at = at - 1
	end
	return count
end

--- The longest run of days that reached the goal.
--- @param days list<Day>
--- @param metric string
--- @param goal integer
--- @return integer
function M.longest_run(days, metric, goal)
	local longest = 0
	local count = 0
	for _, day in ipairs(days) do
		if M.value(day, metric) >= goal then count = count + 1 else count = 0 end
		if count > longest then longest = count end
	end
	return longest
end

--- The largest number of a list, 0 when there is none.
--- @param values list<integer>
--- @return integer
function M.largest(values)
	local best = 0
	for _, value in ipairs(values) do
		if value > best then best = value end
	end
	return best
end

--- Where the largest number of a list first stands, 0 when all are 0 or none().
--- @param values list<integer>
--- @return integer
function M.place_of_largest(values)
	local best = 0
	local place = 0
	for i = 1, #values do
		if Host.item(values, i) > best then
			best = Host.item(values, i)
			place = i
		end
	end
	return place
end

--- What each day of the week adds up to on average, Monday first, from the first day something was typed.
--- @param days list<Day>
--- @param count integer The days of the period.
--- @param metric string
--- @param weekday integer Today: 1 is Monday.
--- @return list<integer>
function M.by_weekday(days, count, metric, weekday)
	local out = {} --- @type list<integer>
	local first = 0
	for i = 1, #days do
		if first == 0 and i > #days - count and Host.item(days, i).keys > 0 then first = i end
	end
	for wanted = 1, WEEK do
		local all = 0
		local met = 0
		local at = #days - weekday + wanted
		if wanted > weekday then at = at - WEEK end
		while first > 0 and at >= first do
			local value = M.value(Host.item(days, at), metric)
			if value > 0 then all = all + value end
			met = met + 1
			at = at - WEEK
		end
		if met == 0 then Host.add(out, 0) else Host.add(out, Host.divide(all, met)) end
	end
	return out
end

return M
