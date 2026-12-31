--- hotstrings/engine/typing_pause.lua

--- ==============================================================================
--- MODULE: Typing Pause
--- DESCRIPTION:
--- Decides when the ignored-window classification is read again while someone
--- types, and owns the one timer that waits for that moment. The read is a
--- synchronous Accessibility call on the one thread that also serves the keys: a
--- slow application holds it for up to half a second (issue 122), and a key
--- pressed meanwhile waits for its end.
---
--- FEATURES & RATIONALE:
--- 1. Never Later: an answer still lives for its whole time to live at most;
---    the caller's own deadline timer reads it then, pause or not. This module
---    only brings the read forward, to a moment when no key is coming.
--- 2. Only For A Typist: without a key since the last read there is nothing to
---    protect, and the cadence of an idle Mac stays the deadline's.
--- 3. Caller's Ports: the caller brings the clock, the scheduler and the read,
---    so every decision is tested without a window or a timer.
--- ==============================================================================

local M = {}

local Timings = require("core.timing.engine.timings")

-- Seconds without a key that read as a pause: longer than the gaps inside a
-- word or between two, so the read does not start in the middle of a burst.
local TYPING_PAUSE_SEC = Timings.sec("hotstrings", "ignored_window_pause_ms")

-- Share of the answer's time to live before which it is not read again: a
-- typist who often pauses would otherwise cost a read at each pause.
local EARLIEST_SHARE = Timings.count("hotstrings", "ignored_window_earliest_percent") / 100

--- What to do now about the next read.
--- @param now number Current time, in seconds.
--- @param read_at number When the current answer was read.
--- @param key_at number|nil When the last key asked for it.
--- @param ttl_sec number How long an answer lives.
--- @return string step "read" now, "wait" and ask again, or "leave" it to the
---   deadline timer.
--- @return number|nil delay_sec Seconds to wait, with "wait" only.
function M.next_step(now, read_at, key_at, ttl_sec)
	local age = now - read_at
	-- A clock set back makes an age negative: the deadline timer settles it.
	if key_at == nil or key_at < read_at or now < key_at or age >= ttl_sec then return "leave", nil end
	local wait = math.max(ttl_sec * EARLIEST_SHARE - age, TYPING_PAUSE_SEC - (now - key_at))
	if wait <= 0 then return "read", nil end
	if age + wait >= ttl_sec then return "leave", nil end
	return "wait", wait
end

--- Creates the watch that brings one caller's read forward to a pause.
--- @param ports table `ttl_sec`; `scheduler` (the TimerScheduler port);
---   `now()`; `read_at()`, when the answer was read; `current()`, whether that
---   answer still stands; `read()`, which reads it again.
--- @return table watch `on_key(now)` and `cancel()`.
function M.new(ports)
	local handle, key_at = nil, nil
	local watch = {}

	local function step(now)
		local action, delay = M.next_step(now, ports.read_at(), key_at, ports.ttl_sec)
		if action == "read" then return ports.read() end
		if action ~= "wait" then return end
		local arming = true
		local timer, committed = ports.scheduler.after(delay, function()
			-- A timer that runs before it is armed measured no pause.
			if arming then return end
			handle = nil
			if ports.current() then step(ports.now()) end
		end)
		arming = false
		if committed == true and timer.fired ~= true then handle = timer end
	end

	--- Notes a key that was answered, and waits for the pause after it.
	--- @param now number Current time, in seconds.
	function watch.on_key(now)
		key_at = now
		if handle == nil then step(now) end
	end

	--- Forgets the keys and stops waiting.
	--- @return boolean canceled False keeps the timer that refused, for a retry.
	function watch.cancel()
		if handle and ports.scheduler.cancel(handle) ~= true then return false end
		handle, key_at = nil, nil
		return true
	end

	return watch
end

return M
