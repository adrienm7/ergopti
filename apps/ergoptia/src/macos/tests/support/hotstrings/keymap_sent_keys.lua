--- tests/support/hotstrings/keymap_sent_keys.lua

--- ==============================================================================
--- MODULE: Keymap Sent Keys (macOS test support)
--- DESCRIPTION:
--- Reads the events a keymap tap hands back as the keys the application gets,
--- and places a key at an exact time after the previous one.
--- ==============================================================================

local M = {}

--- The keys a tap returns, as one string: "<" for a Delete, else what each
--- key-down types, or "[name]" for a key that types nothing.
--- @param events table|nil The tap's second result.
--- @return string
function M.sent(events)
	local out = {}
	for _, event in ipairs(events or {}) do
		if event.isDown == true then
			if event.key == "delete" then
				out[#out + 1] = "<"
			else
				out[#out + 1] = event.unicode or ("[" .. tostring(event.key) .. "]")
			end
		end
	end
	return table.concat(out)
end

--- Types `chars` exactly `seconds` after the previous key.
--- @param w table A keymap engine world.
--- @return boolean consumed
--- @return table|nil events
function M.after(w, seconds, chars, fields)
	local Scheduler = require("core.events.timer_scheduler")
	local previous = Scheduler.hotstring_time
	local at = w.state.last_key_time + seconds
	Scheduler.hotstring_time = function() return at end
	local consumed, events = w.down(0, chars, fields)
	Scheduler.hotstring_time = previous
	return consumed, events
end

return M
