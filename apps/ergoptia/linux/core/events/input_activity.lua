--- core/events/input_activity.lua

--- ==============================================================================
--- MODULE: Keyboard Activity Clock (Linux)
--- DESCRIPTION:
--- Remembers when the last physical key went down, so the daemon's periodic
--- tick can tell "the user is typing" from "the keyboard is quiet" before it
--- touches the configuration folder.
---
--- FEATURES & RATIONALE:
--- 1. One thread carries both. The daemon's LuaJIT loop runs the 250 ms tick
---    and the keyboard pump in turn, so every synchronous file call the tick
---    makes delays the next key by its own duration. On a configuration folder
---    on a network share that is one round trip per metadata call (measured
---    50 times a local call on loopback SMB, 5 to 30 ms over Wi-Fi), and a
---    tester's typing lag went away once his folder left the share.
--- 2. Background work waits for a pause. The metrics ledger export and import,
---    the summary written while SQLite is unavailable and the personal file's
---    identity check run only once the keyboard has been quiet for
---    [debounce] config_folder_idle_ms; none of them is due at a given key.
--- 3. Nothing on the key path but a clock read. note_press() stores one
---    number; it never logs, allocates or touches a file.
--- ==============================================================================

local M = {}

local Monotonic = require("core.logger.engine.monotonic")
local Timings = require("core.timing.engine.timings")




-- =====================================
-- =====================================
-- ======= 1/ State ====================
-- =====================================
-- =====================================

-- Monotonic instant of the last physical key press, nil before the first.
local _last_press_ms = nil




-- =====================================
-- =====================================
-- ======= 2/ Public API ===============
-- =====================================
-- =====================================

--- Records a physical key press. Called on the keyboard path: one clock read.
--- @param now_ms number|nil Monotonic instant of the press (the clock's own by default).
function M.note_press(now_ms)
	_last_press_ms = now_ms or Monotonic.now_ms()
end

--- Whether the keyboard has been quiet long enough for the tick to touch the
--- configuration folder. True before the first press.
--- @param now_ms number|nil Monotonic instant to judge at (the clock's own by default).
--- @return boolean quiet
function M.config_folder_quiet(now_ms)
	if _last_press_ms == nil then return true end
	local now = now_ms or Monotonic.now_ms()
	return now - _last_press_ms >= Timings.ms("debounce", "config_folder_idle_ms")
end

--- Test seam: forgets the last press.
function M._reset()
	_last_press_ms = nil
end

return M
