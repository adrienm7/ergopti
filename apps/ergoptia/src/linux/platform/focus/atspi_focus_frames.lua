--- platform/focus/atspi_focus_frames.lua

--- ==============================================================================
--- MODULE: Focus Worker Frames
--- DESCRIPTION:
--- Says whether one message of the resident focus worker has the shape its kind
--- requires, and copies the field a snapshot names. The watcher owns the order,
--- the age and the authority of what it reads; nothing here is retained.
--- ==============================================================================

local M = {}

-- The kinds that carry nothing the watcher must check.
local BARE_KINDS = { heartbeat = true, unknown = true, absent = true, session_left = true }
local ACCESSIBILITY = { enabled = true, enabled_now = true, unavailable = true }
-- Screen pixels: no desktop is larger, and a wild value is a broken frame.
local MAX_PIXEL = 1000000

local function is_count(value)
	return type(value) == "number" and value >= 0 and value % 1 == 0
end

--- Geometry of the focused field's caret, never text: integers in screen
--- pixels, a positive height and a non-negative width.
local function is_caret(message)
	for _, field in ipairs({ "x", "y", "w", "h" }) do
		local value = message[field]
		if type(value) ~= "number" or value % 1 ~= 0 or math.abs(value) > MAX_PIXEL then return false end
	end
	return message.h > 0 and message.w >= 0
end

--- Checks one frame.
--- @param message table The decoded frame.
--- @param ready boolean Whether the worker said it is ready.
--- @return boolean valid
--- @return table|nil field { role, bus, path } of a snapshot in the active window.
function M.admit(message, ready)
	local kind = message.kind
	if BARE_KINDS[kind] then return true end
	if kind == "ready" then return message.accessibility == nil or ACCESSIBILITY[message.accessibility] == true end
	if kind == "caret" then return is_caret(message) end
	if kind == "title" then return ready and type(message.title) == "string" end
	if kind ~= "snapshot" then return false end
	if not ready or not is_count(message.role) or type(message.active_scope) ~= "boolean" then return false end
	if message.selected ~= nil and not is_count(message.selected) then return false end
	if message.active_scope == true and type(message.bus) == "string" and message.bus:match("^:%d+%.%d+$")
		and type(message.path) == "string" and message.path:match("^/[%w_/]+$") then
		return true, { role = message.role, bus = message.bus, path = message.path }
	end
	return true
end

return M
