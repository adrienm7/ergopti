--- shortcuts/engine/caps_word_contacts.lua

--- ==============================================================================
--- MODULE: CapsWord Touch Reports (Linux)
--- DESCRIPTION:
--- Reads one touch report until its closing frame: how many fingers land in it
--- and how many of them the device names a palm. A kernel sends a landing once,
--- so a finger already resting when CapsWord starts is never seen here.
--- ==============================================================================

local M = {}

local InputEvent = require("platform.input.event")

-- The report being read for each pointer, by reader slot.
local _reports = {}

--- Forgets every unfinished report (a new session).
function M.reset()
	_reports = {}
end

--- Reads one line of a report.
--- @param code integer EV_KEY or EV_ABS code of a "contact" event.
--- @param value integer
--- @param slot string
local function read_line(code, value, slot)
	local report = _reports[slot] or { fingers = 0, palms = 0, touch = false }
	_reports[slot] = report
	if code == InputEvent.BTN_TOUCH then report.touch = report.touch or value == InputEvent.VALUE_DOWN
	elseif code == InputEvent.ABS_MT_TRACKING_ID and value >= 0 then report.fingers = report.fingers + 1
	elseif code == InputEvent.ABS_MT_TOOL_TYPE and value == InputEvent.MT_TOOL_PALM then report.palms = report.palms + 1 end
end

--- Whether the event closes a report that landed a finger or a pen.
--- @param kind string "contact" (one line of a report), "frame" (its end), "reset"
---   or "dropped" (the source restarted); any other event is none of a report.
--- @param code integer|nil
--- @param value integer|nil
--- @param source string|nil The pointer's reader slot.
--- @return boolean
function M.landed(kind, code, value, source)
	local slot = source or ""
	if kind == "contact" then read_line(code, value, slot); return false end
	if kind ~= "frame" and kind ~= "reset" and kind ~= "dropped" then return false end
	local report = _reports[slot]
	_reports[slot] = nil
	if kind ~= "frame" or not report then return false end
	if report.fingers > 0 then return report.fingers > report.palms end
	return report.touch and report.palms == 0
end

return M
