--- platform/focus/atspi_selection_answer.lua

--- ==============================================================================
--- MODULE: AT-SPI Selection Answer (Linux)
--- DESCRIPTION:
--- Admits what the cold helper answered to one explicit selection request: the
--- selected text of the field that was asked, and of no other, or the reason that
--- field gives instead with the text at its caret.
--- ==============================================================================

local M = {}

local CaretText = require("platform.focus.atspi_caret_text")

-- What a field that has no selected text to give answers instead.
local REASONS = { no_selection = true, too_long = true }

--- Whether a record names the field that was asked.
local function names(record, field)
	return type(record) == "table" and record.bus == field.bus and record.path == field.path and record.role == field.role
end

--- Whether a value is a character offset at or after `least`.
local function is_offset(value, least)
	return type(value) == "number" and value >= least and value % 1 == 0
end

--- Whether a value is an exact range of at most `limit` characters.
--- @param span any
--- @param limit number
--- @return boolean
function M.is_span(span, limit)
	return type(span) == "table" and is_offset(span.first, 0) and is_offset(span.last, span.first + 1)
		and span.last - span.first <= limit
end

--- Admits one answer.
--- @param body string What the helper printed.
--- @param field table { bus, path, role } The field that was asked.
--- @param span table|nil { first, last } The exact range that was asked.
--- @return table|nil selection { bus, path, role, first, last, text }
--- @return string|nil reason "no_selection" or "too_long", when the field itself said so.
--- @return table|nil around The text at the caret (atspi_caret_text.lua).
function M.admit(body, field, span)
	local encoded = body:match("^SELECTION:(.*)$")
	if not encoded then return nil end
	local decoded, frame = pcall(require("core.text.engine.json").decode, encoded)
	if not decoded or type(frame) ~= "table" or not names(frame.field, field) then return nil end
	if REASONS[frame.reason] then return nil, frame.reason, CaretText.admit(frame.around) end
	local selection = frame.selection
	if not names(selection, field) or not M.is_span(selection, math.huge)
		or type(selection.text) ~= "string" or selection.text == "" then return nil end
	if span and (selection.first ~= span.first or selection.last ~= span.last) then return nil end
	return { bus = selection.bus, path = selection.path, role = selection.role,
		first = selection.first, last = selection.last, text = selection.text }
end

return M
