--- tests/unit/keyboard/engine/regeneration/test_layout_retries.lua

--- ==============================================================================
--- MODULE: Layout Refresh Timer And Retry Tests
--- DESCRIPTION:
--- Pins the timers behind a layout change: one per event, replaced by a newer
--- one, armed again within a bounded budget when macOS refuses it, and closed
--- explicitly when the budget is spent, so nobody waits for a refresh that will
--- never run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local activate = Fixture.activate
local assert_answered = Fixture.assert_answered
local layout_timers = Fixture.layout_timers
local recorder = Fixture.recorder
local with_remap = Fixture.with_remap

--- Replaces the native timer constructor and records the delays asked of it.
--- @param build function fn(attempt, callback, create) -> handle; `create` is the
---   scenario's own constructor.
--- @return table delays Seconds, in the order they were asked.
local function replace_timers(build)
	local create = _G.hs.timer.doAfter
	local delays = {}
	_G.hs.timer.doAfter = function(delay, callback)
		delays[#delays + 1] = delay
		return build(#delays, callback, function() return create(delay, callback) end)
	end
	return delays
end

--- Gives native file handles a stop() method while a scenario runs: the host's
--- timers are userdata, which Lua code cannot create.
--- @param stop function Method of the native handle.
--- @param body function Receives one such handle.
local function with_native_handle(stop, body)
	local methods = getmetatable(io.stdout).__index
	helpers.assert_nil(methods.stop)
	methods.stop = stop
	local ok, err = xpcall(body, debug.traceback, io.stdout)
	methods.stop = nil
	if not ok then error(err, 0) end
end





-- ============================
-- ============================
-- ======= 1/ One Timer =======
-- ============================
-- ============================

helpers.describe("the timer of a layout change", function()
	helpers.it("belongs to the newest change", function()
		with_remap(nil, function(_, calls)
			calls.change_layout("layout-b")
			local older = layout_timers(calls)[1]
			helpers.assert_eq(older.delay, 0.5, "macOS needs this long to publish the key map")
			calls.change_layout("layout-c")
			helpers.assert_eq(older.running, false, "the older timer is stopped")
			helpers.assert_eq(#layout_timers(calls), 1)
			older:fire(true)
			helpers.assert_eq(calls.resolve_count, 0, "a callback already queued does nothing")
			helpers.assert_eq(#layout_timers(calls), 1, "and does not take the newer timer away")
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(calls.resolved_revision, "layout-c")
		end)
	end)

	helpers.it("is replaced although the older one refuses to stop", function()
		with_remap(nil, function(_, calls)
			calls.change_layout("layout-b")
			local older = layout_timers(calls)[1]
			older.stop = function() error("native stop") end
			calls.change_layout("layout-c")
			older.running = false
			helpers.assert_eq(#layout_timers(calls), 1)
			helpers.assert_eq(calls.log_count("error"), 0)
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(calls.resolve_count, 1)
		end)
	end)

	helpers.it("is not doubled by a lease that settles meanwhile", function()
		with_remap(nil, function(_, calls)
			calls.change_layout("layout-b")
			for _, phase in ipairs({ "active", "paused", "prepared", "idle" }) do
				calls.phase_listener(phase, calls.status_token)
				helpers.assert_eq(#calls.hs_timers, 1, phase .. ": the armed timer is kept, not replaced")
				helpers.assert_eq(#layout_timers(calls), 1, phase)
			end
		end)
	end)

	helpers.it("does nothing once the bridge is torn down", function()
		with_remap(nil, function(remap, calls)
			calls.change_layout("layout-b")
			local timer = layout_timers(calls)[1]
			remap.revoke("reload")
			timer:fire(true)
			helpers.assert_eq(calls.resolve_count, 0)
			calls.phase_listener("idle", nil)
			helpers.assert_eq(#calls.hs_timers, 1, "a revoked bridge replays no event")
			helpers.assert_eq(calls.log_count("error") + calls.log_count("warn"), 0)
		end)
	end)

	helpers.it("is disarmed by the end of the lease once a teardown was asked", function()
		with_remap(nil, function(remap, calls)
			remap.revoke("reload")
			calls.input_source_callback("layout-b")
			calls.phase_listener("idle", nil)
			for _, timer in ipairs(calls.hs_timers) do timer:fire(true) end
			helpers.assert_eq(calls.resolve_count, 0, "a bridge that is leaving resolves nothing more")
		end)
	end)

	helpers.it("may be a native handle", function()
		with_native_handle(function() return true end, function(handle)
			with_remap(nil, function(_, calls)
				local fire = nil
				replace_timers(function(_, callback) fire = callback; return handle end)
				calls.change_layout("layout-b")
				helpers.assert_eq(calls.log_count("error"), 0)
				fire()
				helpers.assert_eq(calls.resolve_count, 1)
			end)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Refused Timer =======
-- ================================
-- ================================

helpers.describe("a layout timer macOS refuses", function()
	helpers.it("is asked for again, and the refresh still runs", function()
		for label, refuse in pairs({
			["nothing"] = function() return nil end,
			["raised"] = function() error("no run loop") end,
			["a number"] = function() return 7 end,
			["no stop"] = function() return {} end,
			["a dead native handle"] = function() return io.stdout end,
		}) do
			with_remap(nil, function(_, calls)
				local delays = replace_timers(function(attempt, callback, create)
					if attempt == 1 then return refuse(callback) end
					return create()
				end)
				calls.change_layout("layout-b")
				helpers.assert_eq(delays, { 0.5, 1.0 }, label)
				helpers.assert_eq(calls.log_count("error", "Could not schedule Layout-change layout refresh"), 1, label)
				helpers.assert_eq(calls.log_count("warn", "retry 1/3 in 1.0 s (timer-arm-failed)"), 1, label)
				layout_timers(calls)[1]:fire()
				helpers.assert_eq(calls.resolve_count, 1, label)
			end)
		end
	end)

	helpers.it("is stopped when it fired before it was returned", function()
		local stopped = { count = 0 }
		local function stop() stopped.count = stopped.count + 1; error("already gone") end
		with_native_handle(stop, function(native)
			for label, build in pairs({
				["a table"] = function() return { stop = stop } end,
				["a native handle"] = function() return native end,
			}) do
				with_remap(nil, function(_, calls)
					stopped.count = 0
					replace_timers(function(attempt, callback, create)
						if attempt > 1 then return create() end
						callback()
						return build()
					end)
					calls.change_layout("layout-b")
					helpers.assert_eq(calls.resolve_count, 0, label .. ": an unowned callback does nothing")
					helpers.assert_eq(stopped.count, 1, label .. ": the unowned timer is not left running")
					helpers.assert_eq(calls.log_count("warn", "(timer-arm-failed)"), 1, label)
					helpers.assert_eq(#layout_timers(calls), 1, label)
				end)
			end
		end)
	end)
end)

helpers.describe("the delay before a refused timer is asked for again", function()
	helpers.it("waits at least as long as macOS needs to publish the key map", function()
		with_remap(nil, function(_, calls)
			package.loaded["core.timing.engine.timings"] = { sec = function() return 5 end }
			package.loaded["keyboard.engine"] = nil
			local slow = require("keyboard.engine")
			helpers.assert_true(slow.init({ expand_path = function(path) return path end, read = function() end }))
			local delays = replace_timers(function(attempt, _, create)
				if attempt ~= 1 then return create() end
			end)
			calls.change_layout("layout-b")
			helpers.assert_eq(delays, { 5, 5 }, "the key map is not published yet")
			calls.pause_queries_until_failure = 1
			calls.change_layout("layout-c")
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(delays, { 5, 5, 5, 1.0 }, "the settle delay is paid: only the retry's own remains")
		end)
	end)

	helpers.it("does not pay the settle delay twice for a replay that could not be armed", function()
		with_remap(nil, function(_, calls)
			package.loaded["core.timing.engine.timings"] = { sec = function() return 5 end }
			package.loaded["keyboard.engine"] = nil
			local slow = require("keyboard.engine")
			helpers.assert_true(slow.init({ expand_path = function(path) return path end, read = function() end }))
			local delays = replace_timers(function(attempt, _, create)
				if attempt ~= 2 then return create() end
			end)
			calls.phase = "stopping"
			calls.change_layout("layout-b")
			layout_timers(calls)[1]:fire()
			calls.phase_listener("idle", nil)
			helpers.assert_eq(delays, { 5, 0, 1.0 })
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Bounded Retries =======
-- ==================================
-- ==================================

helpers.describe("a layout refresh that keeps failing", function()
	helpers.it("stops after its three retries and says so", function()
		with_remap(nil, function(_, calls, ports)
			ports.shortcuts.is_paused = function() error("no pause state") end
			calls.change_layout("layout-b")
			local delays = {}
			while layout_timers(calls)[1] do
				delays[#delays + 1] = layout_timers(calls)[1].delay
				layout_timers(calls)[1]:fire()
				helpers.assert_true(#delays < 10, "the retries must be bounded")
			end
			helpers.assert_eq(delays, { 0.5, 1.0, 10.0, 30.0 })
			for attempt, delay in ipairs({ "1.0", "10.0", "30.0" }) do
				helpers.assert_eq(calls.log_count("warn",
					string.format("Layout-change layout refresh retry %d/3 in %s s (pause-state-unavailable)", attempt, delay)), 1)
			end
			helpers.assert_eq(calls.log_count("error", "Layout-change layout refresh exhausted after 3 retry attempt(s); "
				.. "the current lease state was retained (pause-state-unavailable)"), 1)
			calls.phase_listener("prepared", calls.status_token)
			helpers.assert_eq(#layout_timers(calls), 0, "an exhausted event is over")
		end)
	end)

	helpers.it("gives a new change a new budget", function()
		with_remap(nil, function(_, calls, ports)
			ports.shortcuts.is_paused = function() error("no pause state") end
			calls.change_layout("layout-b")
			for _ = 1, 3 do layout_timers(calls)[1]:fire() end
			helpers.assert_eq(calls.log_count("warn", "retry 3/3"), 1)
			calls.change_layout("layout-c")
			helpers.assert_eq(layout_timers(calls)[1].delay, 0.5)
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(calls.log_count("warn", "retry 1/3"), 2)
		end)
	end)

	helpers.it("keeps counting across a lease that settles in between", function()
		with_remap({ initial_phase = "active" }, function(_, calls, ports)
			ports.lease.status = function() error("status lost") end
			calls.change_layout("layout-b")
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(calls.log_count("warn", "retry 1/3"), 1)
			ports.lease.status = function()
				return calls.phase, { token = calls.status_token, activation_blocked = false }
			end
			calls.phase = "stopping"
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(#layout_timers(calls), 0, "the event waits for the lease")
			ports.shortcuts.is_paused = function() error("no pause state") end
			calls.phase_listener("idle", nil)
			layout_timers(calls)[1]:fire()
			helpers.assert_eq(calls.log_count("warn", "retry 2/3 in 10.0 s (pause-state-unavailable)"), 1)
		end)
	end)
end)

helpers.describe("what waits for a layout refresh that keeps failing", function()
	helpers.it("releases the regeneration that waited for it", function()
		with_remap(nil, function(remap, calls)
			calls.change_layout("layout-b")
			local on_done, answers = recorder()
			helpers.assert_eq(remap.regenerate(on_done), true)
			calls.pause_queries_until_failure = nil
			local shortcuts = package.loaded["shortcuts.engine"]
			shortcuts.is_paused = function() error("no pause state") end
			for _ = 1, 3 do layout_timers(calls)[1]:fire() end
			helpers.assert_eq(#answers, 0, "the request waits as long as a retry is left")
			layout_timers(calls)[1]:fire()
			assert_answered(answers, false, "layout-refresh-exhausted")
			helpers.assert_eq(#calls.builds, 0)
		end)
	end)

	helpers.it("leaves an automatic recovery fail-closed until the next change", function()
		with_remap(nil, function(remap, calls, ports)
			activate(remap, calls)
			calls.fail_generation()
			calls.remaining_layout_timer_failures = 4
			calls.change_layout("layout-b")
			helpers.assert_eq(calls.log_count("error",
				"exhausted after 3 retry attempt(s); remap recovery remains fail-closed until a new layout event (timer-arm-failed)"), 1)
			helpers.assert_eq(calls.log_count("error", "the current lease state was retained"), 0)
			local builds = #calls.builds
			for _ = 1, 10 do calls.fire_next_async_timer() end
			helpers.assert_eq(#calls.builds, builds, "no rules are built for a layout nobody could read")
			helpers.assert_type(ports.lease.status(), "string")
			calls.change_layout("layout-c")
			helpers.assert_true(calls.drain_until(function() return calls.phase == "starting" end))
			helpers.assert_eq(calls.builds[#calls.builds].layout, "layout-c")
		end)
	end)
end)
