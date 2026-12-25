--- platform/focus/atspi/frames.lua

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

local function is_count(value)
	return type(value) == "number" and value >= 0 and value % 1 == 0
end

--- Geometry of the focused field's caret, never text: integers in screen
--- pixels, a positive height and a non-negative width. No desktop is a million
--- pixels wide: a larger value is a broken frame.
local function is_caret(message)
	for _, field in ipairs({ "x", "y", "w", "h" }) do
		local value = message[field]
		if type(value) ~= "number" or value % 1 ~= 0 or math.abs(value) > 1000000 then return false end
	end
	return message.h > 0 and message.w >= 0
end

--- A field's role and scope, with the selected length when it was asked for.
local function is_snapshot(message)
	return is_count(message.role) and type(message.active_scope) == "boolean"
		and (message.selected == nil or is_count(message.selected))
end

--- The field a snapshot names in the active window; nil for any other window.
local function field_of(message)
	if message.active_scope ~= true or type(message.bus) ~= "string" or type(message.path) ~= "string" then return nil end
	if not message.bus:match("^:%d+%.%d+$") or not message.path:match("^/[%w_/]+$") then return nil end
	return { role = message.role, bus = message.bus, path = message.path }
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
	if kind == "pasted" then return is_count(message.paste) end
	if kind == "title" then return ready and type(message.title) == "string" end
	if kind ~= "snapshot" or not ready or not is_snapshot(message) then return false end
	return true, field_of(message)
end

return M
