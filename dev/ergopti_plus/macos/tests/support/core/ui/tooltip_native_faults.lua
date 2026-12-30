--- tests/support/core/ui/tooltip_native_faults.lua

--- ==============================================================================
--- MODULE: Tooltip Native Fault Tables
--- DESCRIPTION:
--- Every way an event tap can fail to start and a timer can fail to be armed.
--- Both interactive tooltips own the same kind of native objects, so they are
--- held to the same list, each entry with the cause its report must name.
--- ==============================================================================

local M = {}

--- Drops the "file:line: " prefix Lua gives a raised message.
--- @param message any
--- @return string
function M.reason(message)
	return (tostring(message):gsub("^.-:%d+: ", ""))
end

-- `detail` is what the report says after the tap's label, nil when nothing;
-- `unnamed` marks a report that carries no label; `made` is false without a tap.
M.TAP_START = {
	{ name = "cannot be made", fault = function() error("no tap", 0) end, made = false, unnamed = true, detail = "no tap" },
	{ name = "is not made", fault = function() return nil end, made = false },
	{ name = "has no start", fault = function(tap) tap.start = nil; return tap end },
	{ name = "raises on start", detail = "start",
		fault = function(tap) tap.start = function(self) self.enabled = true; error("start", 0) end; return tap end },
	{ name = "does not enable", detail = "CGEventTapCreate failed",
		fault = function(tap) tap.start = function(self) return self end; return tap end },
	{ name = "answers no boolean", detail = "CGEventTapCreate failed", fault = function(tap)
		tap.isEnabled = function(self) return self.stops == 0 and 1 or false end; return tap end },
	{ name = "raises on its status", detail = "status", fault = function(tap)
		tap.isEnabled = function(self) if self.stops == 0 then error("status", 0) end; return false end; return tap end },
}

-- `owed` marks a timer that can never be proven stopped.
M.TIMER_ARM = {
	{ name = "raises", fault = function() error("no timer", 0) end, detail = "no timer" },
	{ name = "answers nothing", fault = function() return nil end, detail = "running status is unavailable" },
	{ name = "answers a timer it cannot stop", fault = function(timer) timer.stop = nil; return timer end, owed = true,
		detail = "timer did not start" },
	{ name = "answers a stopped timer", fault = function(timer) timer.live = false; return timer end,
		detail = "timer did not start" },
	{ name = "answers a timer of unknown state", detail = "status", fault = function(timer)
		timer.running = function(self) if self.stops == 0 then error("status", 0) end; return false end; return timer end },
	{ name = "answers a timer whose state is no boolean", detail = "timer did not start", fault = function(timer)
		timer.running = function(self) return self.stops == 0 and 1 or false end; return timer end },
	{ name = "answers a timer with no state", fault = function(timer) timer.running = nil; return timer end, owed = true,
		detail = "running status is unavailable" },
}

return M
