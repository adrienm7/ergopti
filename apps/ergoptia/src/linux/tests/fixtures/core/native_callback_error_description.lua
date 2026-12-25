--- tests/fixtures/core/native_callback_error_description.lua
--- ==============================================================================
--- MODULE: Native Callback Error Description Regression
--- DESCRIPTION:
--- Runs one actual libuv callback path per interpreter so an uncaught native
--- callback error cannot prevent the remaining registered cases from executing.
--- Bounded real successor/watchdog timers prove continuation and exact cleanup.
--- The watchdog ends a hang after a minute. It is short only where it must fire or be
--- overdue: 30 ms everywhere turned the test red on a loaded machine.
--- A supplied throwing error-object formatter is an explicit callback input.
--- ==============================================================================

local source = debug.getinfo(1, "S").source:gsub("^@", "")
local root = assert(source:match("^(.*)/tests/fixtures/core/native_callback_error_description%.lua$"))
package.path = root .. "/?.lua;" .. root .. "/?/init.lua;"
	.. root .. "/../_shared/?.lua;" .. root .. "/../_shared/?/init.lua;" .. package.path
-- This process owns the trusted command resolver (no test helpers here).
require("tests.support.core.system_commands_init")
local uv = require("luv")
local Scheduler = require("core.events.timer_scheduler")
local Loop = require("core.events.loop")
local scenario = assert(arg[1])
local bad_calls, sibling_calls, watchdog_calls, formatter_calls = 0, 0, 0, 0
local object = arg[2] == "string" and "owned ordinary callback failure" or setmetatable({}, { __tostring = function() formatter_calls = formatter_calls + 1; error("owned error formatter failure", 0) end })
local bad_token, sibling, watchdog, admission
local watchdog_armed = false
local HANG_MS, OVERDUE_MS = 60000, 30
local function start_watchdog(delay_ms)
	uv.update_time()
	assert(uv.timer_start(watchdog, delay_ms, 0, function()
		watchdog_calls = watchdog_calls + 1
		Scheduler.cancelAll()
		if Loop.isRunning() then Loop.stop() else uv.stop() end
	end) == 0)
end
local function arm_watchdog()
	if watchdog_armed then return end
	watchdog_armed = true
	start_watchdog(arg[3] == "no_callback" and OVERDUE_MS or HANG_MS)
end
local function bad()
	arm_watchdog()
	bad_calls = bad_calls + 1
	if bad_calls == 1 then
		-- A timer armed before run admission can stop the loop before any idle
		-- callback. Start continuation only after this actual failing callback.
		sibling = Scheduler.after(0.005, function()
			sibling_calls = sibling_calls + 1
			assert(uv.timer_stop(watchdog) == 0)
			if bad_token then assert(Scheduler.cancel(bad_token)) end
			if Loop.isRunning() then Loop.stop() else uv.stop() end
		end)
		-- A real blocked callback makes both due. The watchdog is started after the
		-- continuation and for longer, so it stays the later one however slow the host is.
		if arg[3] == "blocked_callback" then
			start_watchdog(OVERDUE_MS)
			uv.sleep(OVERDUE_MS + 10)
		end
	end
	error(object, 0)
end
watchdog = assert(uv.new_timer())
print("START actual native " .. scenario)
if arg[4] == "delayed_setup" then uv.sleep(40) end
local options = {}
if scenario == "after" then bad_token = Scheduler.after(0.001, bad)
elseif scenario == "every" then bad_token = Scheduler.every(0.001, bad)
elseif scenario == "idle" then options.onIdle = bad
elseif scenario == "periodic" then options.onPeriodic, options.periodSec = bad, 0.001
elseif scenario == "registered idle" then Loop.add_idle_handler(bad); options.onIdle = function() end
elseif scenario == "deferred" then assert(Loop.defer(bad)); options.onIdle = function() end
else error("unknown scenario") end
-- Native admission, including Loop.run() handle construction, is outside the
-- callback budget. A real prepare handle bounds missing callbacks as well.
-- Timers may run before prepare; bad() arms first in that ordering so the
-- blocked-callback control still makes both successor and watchdog overdue.
admission = assert(uv.new_prepare())
assert(uv.prepare_start(admission, function()
	assert(uv.prepare_stop(admission) == 0)
	uv.close(admission)
	arm_watchdog()
	-- The machine stalls between the start of the watchdog and the callback.
	if arg[4] == "stalled_loop" then uv.sleep(OVERDUE_MS + 10) end
end) == 0)
if arg[3] == "no_callback" then
	assert(scenario == "periodic", "missing callback control requires the periodic path")
	options.onPeriodic = function() end
end
local ok, err
if arg[4] == "delayed_admission" then uv.sleep(40) end
if scenario == "after" or scenario == "every" then ok, err = pcall(uv.run)
else ok, err = pcall(Loop.run, options) end
if sibling then
	assert(Scheduler.cancel(sibling))
	sibling = nil
end
Scheduler.cancelAll()
for _ = 1, 4 do uv.run("nowait") end
local resources = {}
uv.walk(function(handle) resources[#resources + 1] = handle end)
assert(#resources == 1 and resources[1] == watchdog and not uv.is_closing(watchdog), "callback failure lost ownership")
assert(uv.timer_stop(watchdog) == 0)
uv.close(watchdog)
for _ = 1, 4 do uv.run("nowait") end
local count = 0
uv.walk(function() count = count + 1 end)
print(string.format("RETURN ok=%s bad=%d sibling=%d watchdog=%d active=%d residual=%d formatter=%d", tostring(ok), bad_calls, sibling_calls, watchdog_calls, Scheduler.activeCount(), count, formatter_calls))
if arg[3] == "no_callback" then
	assert(ok and bad_calls == 0 and sibling_calls == 0 and watchdog_calls == 1 and count == 0 and Scheduler.activeCount() == 0 and formatter_calls == 0)
else
	assert(ok and bad_calls > 0 and sibling_calls == 1 and watchdog_calls == 0 and count == 0 and Scheduler.activeCount() == 0 and formatter_calls == 0)
end
