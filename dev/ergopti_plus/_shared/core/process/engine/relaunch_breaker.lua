--- _shared/core/process/engine/relaunch_breaker.lua

--- ==============================================================================
--- MODULE: Helper Relaunch Breaker
--- DESCRIPTION:
--- The exit-loop breaker every automatic launch of a helper process goes
--- through: it admits a launch, hears how the child ended, spaces the next
--- launch after an early exit with a doubling backoff and, after a bounded
--- number of early exits in a row, refuses every later launch with one logged
--- error and one call that lets the owner show the user a state.
---
--- FEATURES & RATIONALE:
--- 1. Bounded by construction: a helper that exits as soon as it starts can
---    never be relaunched more than `max_attempts` times. The permissions
---    assistant relaunched its drag icon on every 500 ms tick, so an icon
---    process that exited by itself flashed a Dock tile twice a second for as
---    long as the window stayed open (field report 2026-12-20).
--- 2. Early exit, not any exit: a run shorter than `stable_ms` that nobody
---    asked to end counts as a failed launch; a run that lasted is healthy and
---    clears the count, and an exit the owner requested is never a failure.
--- 3. Quiet while waiting: a refused admission logs nothing, because the
---    owner's caller is often a timer; the only error is the trip itself.
--- 4. Pure: the clock, the logger and the trip callback are injected, so both
---    Lua drivers use it and a test drives it with a fake clock.
--- ==============================================================================

local M = {}

-- Why admit() refused, returned as its second value.
M.BACKING_OFF = "backing_off"
M.TRIPPED = "tripped"
M.RUNNING = "running"

--- Checks one positive integer option.
--- @param value any The option's value.
--- @param name string The option's name, for the error.
local function require_count(value, name)
	if type(value) ~= "number" or value < 1 or value % 1 ~= 0 then
		error("relaunch_breaker.new: " .. name .. " must be a positive integer", 3)
	end
end

--- Checks one non-negative finite duration option.
--- @param value any The option's value.
--- @param name string The option's name, for the error.
local function require_duration(value, name)
	if type(value) ~= "number" or value ~= value or value < 0 or value == math.huge then
		error("relaunch_breaker.new: " .. name .. " must be a finite duration in milliseconds", 3)
	end
end

--- Builds the breaker of one helper.
--- @param opts table { label: string, max_attempts: integer, backoff_ms: number, stable_ms: number,
---   now_ms: function() -> number (monotonic), logger: table (error method), tag: string,
---   on_trip: function(failures: integer, detail: string)|nil }
--- @return table breaker
function M.new(opts)
	if type(opts) ~= "table" then error("relaunch_breaker.new: options table required", 2) end
	if type(opts.label) ~= "string" or opts.label == "" then
		error("relaunch_breaker.new: label must be a non-empty string", 2)
	end
	require_count(opts.max_attempts, "max_attempts")
	require_duration(opts.backoff_ms, "backoff_ms")
	require_duration(opts.stable_ms, "stable_ms")
	if type(opts.now_ms) ~= "function" then error("relaunch_breaker.new: now_ms must be a function", 2) end
	if type(opts.logger) ~= "table" or type(opts.logger.error) ~= "function" then
		error("relaunch_breaker.new: logger must have an error method", 2)
	end
	if type(opts.tag) ~= "string" then error("relaunch_breaker.new: tag must be a string", 2) end
	if opts.on_trip ~= nil and type(opts.on_trip) ~= "function" then
		error("relaunch_breaker.new: on_trip must be a function", 2)
	end

	local breaker = {}
	local failures = 0
	local tripped = false
	local started_ms = nil
	local not_before_ms = nil
	local launches = 0

	--- Asks whether a launch may happen now; records it as started when it may.
	--- @return boolean admitted
	--- @return string|nil reason M.BACKING_OFF, M.TRIPPED or M.RUNNING when refused.
	function breaker.admit()
		if tripped then return false, M.TRIPPED end
		if started_ms ~= nil then return false, M.RUNNING end
		local now = opts.now_ms()
		if not_before_ms ~= nil and now < not_before_ms then return false, M.BACKING_OFF end
		started_ms = now
		launches = launches + 1
		return true
	end

	--- Withdraws the launch admit() recorded, when it never produced a process.
	function breaker.abandon()
		started_ms = nil
	end

	--- Hears how the admitted child ended.
	--- @param requested boolean True when the owner asked it to end.
	--- @param detail string|nil What the child said, named in the trip error.
	--- @return boolean tripped_now True on the exit that tripped the breaker.
	function breaker.exited(requested, detail)
		if started_ms == nil then return false end
		local now = opts.now_ms()
		local lived_ms = now - started_ms
		started_ms = nil
		if requested == true then return false end
		if lived_ms >= opts.stable_ms then
			failures = 0
			not_before_ms = nil
			return false
		end
		failures = failures + 1
		if failures < opts.max_attempts then
			not_before_ms = now + opts.backoff_ms * 2 ^ (failures - 1)
			return false
		end
		tripped = true
		local text = tostring(detail)
		opts.logger.error(opts.tag, "%s exited early %d times in a row; it is not relaunched again: %s.",
			opts.label, failures, text)
		if opts.on_trip ~= nil then opts.on_trip(failures, text) end
		return true
	end

	--- @return boolean tripped True once the breaker refuses every launch.
	function breaker.tripped() return tripped end

	--- @return integer launches How many launches the breaker admitted since it was built or reset.
	function breaker.launches() return launches end

	--- Starts afresh, for a new request from the user (a window opened again).
	function breaker.reset()
		failures, tripped, started_ms, not_before_ms, launches = 0, false, nil, nil, 0
	end

	return breaker
end

return M
