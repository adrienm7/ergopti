--- core/events/idle_wait.lua

--- ==============================================================================
--- MODULE: Event Loop Idle Wait Policy (Linux)
--- DESCRIPTION:
--- How long the event loop may sleep at the end of an idle tick. The sleep ends
--- as soon as a descriptor it polls is readable, so its length only bounds the
--- work no descriptor announces.
---
--- FEATURES & RATIONALE:
--- 1. Short while the user is there. 8 ms is above 120 Hz, finer than any frame
---    the webviews paint, for the tray, the GTK pump and the deferred callbacks.
--- 2. Long once nobody is. At 8 ms an untouched machine woke 125 times a second
---    to find nothing, on battery too. The delay before that is longer than every
---    window a key leaves open on the tick (tap-holds, one-shot Shift).
--- 3. Never late for a deadline the loop knows: a wait is cut to the scheduler's
---    next one-shot and the next deferred callback, a long one to every libuv
---    timer, here, and to GLib's next timer in the input reader
---    (evdev_reader.wait_any_readable). A preview due in 30 ms used to be drawn
---    up to 8 ms later, behind the sleep that had just started.
--- 4. Only input counts as activity. A socket or a child's exit ends the wait
---    each time by itself; counting them kept an idle machine awake, since a
---    background flush or a sampler completes every few seconds.
--- ==============================================================================

local M = {}

--- The milliseconds until the first libuv timer is due.
--- @param luv table|nil The libuv binding.
--- @param longest number The answer when none is due sooner.
--- @return number|nil nil when the timers cannot be read.
local function next_timer_ms(luv, longest)
	if not luv or type(luv.timer_get_due_in) ~= "function" then return nil end
	local soonest = longest
	local walked = pcall(luv.walk, function(handle)
		if luv.handle_get_type(handle) ~= "timer" or not luv.is_active(handle) then return end
		soonest = math.min(soonest, luv.timer_get_due_in(handle))
	end)
	return walked and soonest or nil
end

--- Creates the policy of one loop.
--- @param options table { luv = the libuv binding or nil, now_ms = function,
---   short_ms, quiet_after_ms, quiet_ms = numbers (constants.toml [adapters]),
---   next_after_ms = function(longest)|nil the scheduler's next one-shot deadline }
--- @return table policy
function M.new(options)
	local policy = {}
	-- When input last came, taken at the first wait after it; nil until then.
	local last_input_ms = nil

	--- Records input, or a loop that starts: the short wait holds from here.
	function policy.note_input()
		last_input_ms = nil
	end

	--- How long this tick may sleep.
	--- @param cadence_needed boolean Whether a callback draws on the short cadence.
	--- @param deferred table Array of { due_ms } callbacks still waiting.
	--- @return number milliseconds
	function policy.next_ms(cadence_needed, deferred)
		local now = options.now_ms()
		last_input_ms = last_input_ms or now
		local wait
		if cadence_needed or now - last_input_ms < options.quiet_after_ms then
			-- Only the one-shot deadlines: walking every libuv handle at each short
			-- wait would cost more than the waits it shortens.
			wait = options.next_after_ms and options.next_after_ms(options.short_ms) or options.short_ms
		else
			wait = next_timer_ms(options.luv, options.quiet_ms)
			if wait == nil then return options.short_ms end
		end
		for _, entry in ipairs(deferred) do wait = math.min(wait, entry.due_ms - now) end
		return math.max(0, math.ceil(wait))
	end

	return policy
end

return M
