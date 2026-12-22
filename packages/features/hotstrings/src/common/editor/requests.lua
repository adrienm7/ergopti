--- _shared/hotstrings/engine/editor/requests.lua

--- ==============================================================================
--- MODULE: Personal Hotstring Editor Requests (Shared)
--- DESCRIPTION:
--- The macOS and Linux answer to what the personal hotstring editor
--- (_shared/ui/hotstring_editor, bridge hsEditor) asks its host for beyond its
--- own data: the clipboard text for a new hotstring.
---
--- FEATURES & RATIONALE:
--- 1. One reply per request, through the page function the request names, so a
---    page never waits for an answer that was only logged.
--- 2. The clipboard is read only when the page asks, which it does when the user
---    opens the form of a new hotstring. Content its owner marked as concealed (a
---    password manager) is refused by the adapter before it is read, and no
---    clipboard text ever reaches the log.
--- 3. The driver owns the clipboard and the page (ports).
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
-- LuaJIT has no utf8 library.
local utf8_length = require("core.lifecycle.engine.compat.utf8").len

local M = {}

local LOG = "hotstring_editor.requests"




-- ===================================
-- ===================================
-- ======= 1/ Requests ===============
-- ===================================
-- ===================================

--- Answers a new hotstring's form with the clipboard text.
--- @param ports table
--- @param data table { max_chars = integer }
local function new_clipboard(ports, data)
	local max_chars = data.max_chars
	if type(max_chars) ~= "number" or max_chars < 1 then
		Logger.warn(LOG, "A clipboard request without its length limit was refused.")
		return ports.push("newEntryClipboard", { ok = false, reason = "bad_request" })
	end
	local text, reason = ports.read_clipboard()
	if type(text) == "string" and text ~= "" then
		-- An invalid byte sequence has no length and cannot be typed.
		local length = utf8_length(text)
		if length == nil then text, reason = nil, "unreadable"
		elseif length > max_chars then text, reason = nil, "too_long" end
	elseif text ~= nil then
		text, reason = nil, "empty"
	end
	if text == nil then
		Logger.debug(LOG, "A new hotstring starts empty: clipboard %s.", tostring(reason))
		return ports.push("newEntryClipboard", { ok = false, reason = reason or "empty" })
	end
	return ports.push("newEntryClipboard", { ok = true, text = text })
end

local HANDLERS = { new_clipboard = new_clipboard }




-- ===================================
-- ===================================
-- ======= 2/ Public API =============
-- ===================================
-- ===================================

--- Answers one page message when it is one of these requests.
--- @param ports table { push = fn(function_name, payload), read_clipboard = fn() -> text|nil, reason }.
--- @param action any The message's action.
--- @param data any The message's data.
--- @return boolean handled
function M.handle(ports, action, data)
	local handler = HANDLERS[action]
	if handler == nil then return false end
	handler(ports, type(data) == "table" and data or {})
	return true
end

return M
