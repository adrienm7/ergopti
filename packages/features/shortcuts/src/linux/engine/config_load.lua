--- shortcuts/engine/config_load.lua

--- ==============================================================================
--- MODULE: Shortcut Configuration Load With Off-Key Retry (Linux)
--- DESCRIPTION:
--- The tap keys, the script chords and the keyboard shortcuts read their
--- assignments from config.toml the first time a key asks. This owner decides
--- what a failed read does next, the same way for the three of them.
---
--- FEATURES & RATIONALE:
--- 1. Never on a key. A failed read used to be retried by every press: one
---    read per key, a network round trip each when the configuration folder
---    sits on an unreachable share. The failure is kept and raised again on
---    every press without a read.
--- 2. Back on its own. The daemon's tick calls retry(): once
---    [debounce] config_read_retry_ms has passed and the keyboard is quiet
---    (core/events/input_activity.lua), config.toml is read again; a share that
---    came back brings the shortcuts back without a restart. The recovery is
---    logged once, a repeated failure only at DEBUG.
--- 3. Fail fast and say so. The first failure is an ERROR naming the cause;
---    applying a configuration (or a restart) replaces the failure outright.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Monotonic = require("core.logger.engine.monotonic")
local Timings = require("core.timing.engine.timings")
local InputActivity = require("core.events.input_activity")




-- =====================================
-- =====================================
-- ======= 1/ Loader ===================
-- =====================================
-- =====================================

--- Builds the load owner of one shortcut module.
--- @param opts table { log = string, label = string (what the log names),
---   read = fn() (reads config.toml and publishes the assignments, raises on failure),
---   loaded = fn() -> boolean, precheck = fn()|nil (raises without reading; never cached) }
--- @return table loader { load(), retry(now_ms?) -> boolean, clear(), failed() -> boolean }
function M.new(opts)
	assert(type(opts) == "table" and type(opts.log) == "string" and type(opts.label) == "string"
		and type(opts.read) == "function" and type(opts.loaded) == "function"
		and (opts.precheck == nil or type(opts.precheck) == "function"),
		"config_load.new needs log, label, read and loaded")
	local self = {}
	local failure, retry_at = nil, nil

	local function interval() return Timings.ms("debounce", "config_read_retry_ms") end

	--- Loads once. A failed read raises, and raises again without reading.
	function self.load()
		if opts.loaded() then return end
		if failure then error(failure, 0) end
		if opts.precheck then opts.precheck() end
		local read, detail = pcall(opts.read)
		if read then return end
		failure, retry_at = tostring(detail), Monotonic.now_ms() + interval()
		Logger.error(opts.log, "%s not loaded (%s); config.toml is read again while the keyboard is quiet, never on a key.",
			opts.label, failure)
		error(failure, 0)
	end

	--- Reads config.toml again when the failure is due for a retry and the
	--- keyboard is quiet. Called from the daemon's tick, never from a key.
	--- @param now_ms number|nil Monotonic instant (the clock's own by default).
	--- @return boolean recovered
	function self.retry(now_ms)
		if failure == nil then return false end
		local now = now_ms or Monotonic.now_ms()
		if now < retry_at or not InputActivity.config_folder_quiet(now) then return false end
		local read, detail = pcall(function()
			if opts.precheck then opts.precheck() end
			opts.read()
		end)
		if read then
			failure, retry_at = nil, nil
			Logger.info(opts.log, "%s loaded again: config.toml is readable.", opts.label)
			return true
		end
		failure, retry_at = tostring(detail), now + interval()
		Logger.debug(opts.log, "%s still not loaded (%s).", opts.label, failure)
		return false
	end

	--- Forgets the failure: an applied configuration or a test reset replaces it.
	function self.clear()
		failure, retry_at = nil, nil
	end

	--- Whether a failed read is being held.
	--- @return boolean
	function self.failed()
		return failure ~= nil
	end

	return self
end

return M
