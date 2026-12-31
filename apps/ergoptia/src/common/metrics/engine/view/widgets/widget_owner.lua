--- common/metrics/engine/view/widgets/widget_owner.lua

--- ==============================================================================
--- MODULE: Desktop Widgets, When They Read
--- DESCRIPTION:
--- Decides when the statistics are read for the widgets, keeps what a read brought and
--- says whether they are on the screen. Written in the small shared Lua:
--- codegen-widgets.cjs turns it into AutoHotkey for Windows.
---
--- FEATURES & RATIONALE:
--- 1. Nothing is read without a widget that shows it, or the page of the widgets open.
--- 2. A read is made again only once something was typed since the last one and the
---    interval has passed, or when the day changes: a computer at rest reads nothing.
--- 3. A read that fails is said by the widgets, and tried again at the same interval.
--- 4. The words typed are read only for a widget the user added, never for the gallery.
--- ==============================================================================

local Host = require("metrics.engine.view.widgets.widget_host")
local Board = require("metrics.engine.view.widgets.widget_board")
local Catalogue = require("metrics.engine.view.widgets.widget_catalogue")
local Facts = require("metrics.engine.view.widgets.widget_facts")
local Figures = require("metrics.engine.view.widgets.widget_figures")

local M = {}

--- The widgets, what was read for them, and the read that is running.
--- @class Owner
--- @field board Board
--- @field stats Stats
--- @field asked list<Need> What the last read asked.
--- @field is_reading boolean
--- @field was_read boolean
--- @field read_at integer In milliseconds.
--- @field typed integer The mark of the history when it was made.
--- @field day string The day it was made.
--- @field has_page boolean Whether the page of the widgets is open.
--- @field is_shared boolean Whether the screen is shared or presented.

--- @param text string What the file of the widgets holds.
--- @return Owner
function M.fresh(text)
	local asked = {} --- @type list<Need>
	local owner = { board = Board.read(text), stats = Facts.nothing(), asked = asked, is_reading = false, was_read = false,
		read_at = 0, typed = Figures.none(), day = "", has_page = false, is_shared = false } --- @type Owner
	return owner
end

--- Whether the widgets are on the screen.
--- @param owner Owner
--- @return boolean
function M.is_shown(owner)
	local board = owner.board
	if #board.widgets == 0 or board.hidden then return false end
	return not (board.discreet and owner.is_shared)
end

--- Whether anything has to run at all.
--- @param owner Owner
--- @return boolean
function M.is_needed(owner)
	return owner.has_page or #owner.board.widgets > 0 and not owner.board.hidden
end

--- Whether the letters of the keys are shown somewhere.
--- @param owner Owner
--- @return boolean
function M.shows_letters(owner)
	return owner.has_page or Board.shows(owner.board, "letters")
end

--- What has to be read now.
--- @param owner Owner
--- @return list<Need>
local function needs_of(owner)
	local needs = Board.needs(owner.board)
	if owner.has_page then
		for _, kind in ipairs(Catalogue.kinds()) do
			if not kind.private then Facts.need(needs, kind.needs, kind.days) end
		end
	end
	return needs
end

--- Whether the last read asked everything that is needed.
--- @param owner Owner
--- @param needs list<Need>
--- @return boolean
local function has_asked(owner, needs)
	for _, need in ipairs(needs) do
		local is_known = false
		for _, asked in ipairs(owner.asked) do
			if asked.what == need.what and asked.days == need.days then is_known = true end
		end
		if not is_known then return false end
	end
	return true
end

--- What to read now, nothing most of the time. The read is running once this answered
--- something, until took or refused.
--- @param owner Owner
--- @param now integer In milliseconds, never going back.
--- @param typed integer The mark of the history: another one says something was added.
--- @param day string Today.
--- @param is_on boolean Whether the statistics are kept.
--- @param every integer The interval, in milliseconds.
--- @return list<Need>
function M.due(owner, now, typed, day, is_on, every)
	local none = {} --- @type list<Need>
	if not is_on then
		-- The letters of the keys are no statistics.
		local letters = owner.stats.letters
		owner.stats = Facts.nothing()
		owner.stats.letters = letters
		owner.stats.state = "off"
		owner.is_reading = false
		owner.was_read = false
		return none
	end
	if owner.stats.state == "off" then owner.stats.state = "loading" end
	if owner.is_reading or not M.is_needed(owner) then return none end
	local needs = needs_of(owner)
	if #needs == 0 then
		owner.stats.state = "ok"
		return none
	end
	local is_new = not owner.was_read or owner.day ~= day or not has_asked(owner, needs)
	local is_old = now - owner.read_at >= every and (owner.typed ~= typed or owner.stats.state == "unreadable")
	if not is_new and not is_old then return none end
	owner.asked = needs
	owner.is_reading = true
	owner.was_read = true
	owner.read_at = now
	owner.typed = typed
	owner.day = day
	return needs
end

--- Keeps the rows of the read that was running, one list for each thing it asked.
--- @param owner Owner
--- @param answers list<list<list<string>>>
function M.took(owner, answers)
	if not owner.is_reading then return end
	owner.is_reading = false
	if #answers ~= #owner.asked then
		owner.stats.state = "unreadable"
		return
	end
	for i = 1, #answers do Facts.take(owner.stats, Host.item(owner.asked, i), Host.item(answers, i)) end
	owner.stats.state = "ok"
end

--- The read that was running brought nothing.
--- @param owner Owner
function M.refused(owner)
	if not owner.is_reading then return end
	owner.is_reading = false
	owner.stats.state = "unreadable"
end

return M
