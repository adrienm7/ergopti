--- tests/unit/keyboard/engine/regeneration/test_quit_answers_callers.lua

--- ==============================================================================
--- MODULE: Events That Cross A Quit's Answers
--- DESCRIPTION:
--- A quit answers the disable that was waiting before it cancels the recovery of
--- a lost lease. What reaches that recovery in between belongs to an ended
--- lifecycle: it must neither act nor be reported as a new failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.regeneration_fixture")
local World = require("tests.support.keyboard.enabled_state_world")

local ONBOARDING = "keyboard.engine.runtime.onboarding"

--- Quits while a disable waits for the installer.
--- @param options table|nil Options of the scenario.
--- @param prepare function Loses the lease; receives (remap, calls, ports).
--- @param crossing function Runs inside the disable's answer; receives (remap, calls).
--- @param check function Runs after the quit; receives (remap, calls).
local function with_crossed_quit(options, prepare, crossing, check)
	Fixture.with_remap(options, function(remap, calls, ports)
		local installer = World.deferred_onboarding()
		local loaded = package.loaded[ONBOARDING]
		package.loaded[ONBOARDING] = installer
		local ok, err = xpcall(function()
			prepare(remap, calls, ports)
			local crossed = false
			remap.set_enabled(false, function()
				calls.logs = {}
				crossing(remap, calls)
				crossed = true
			end)
			helpers.assert_eq(#installer.pending, 1, "the disable waits for the installer")
			helpers.assert_eq(remap.revoke("quit"), true)
			helpers.assert_eq(crossed, true)
			check(remap, calls)
		end, debug.traceback)
		package.loaded[ONBOARDING] = loaded
		if not ok then error(err, 0) end
	end)
end

--- The newest timer of the recoveries.
local function newest_timer(calls) return calls.adapter_timers[#calls.adapter_timers] end

helpers.describe("a recovery crossed by a quit", function()
	helpers.it("names the quit when the lease is lost again", function()
		with_crossed_quit(nil, function(_, calls) calls.fail_generation() end,
			function(_, calls) calls.phase_listener("failed", "lost-again") end,
			function(_, calls)
				helpers.assert_eq(calls.log_count("debug", "auto-recovery (shutdown-in-progress)"), 1)
			end)
	end)

	helpers.it("reports no failed attempt when its worker leaves", function()
		with_crossed_quit(nil, function(_, calls)
			calls.fail_generation()
			newest_timer(calls):fire()
			helpers.assert_eq(#calls.start_callbacks, 1, "the attempt waits for READY")
		end, function(_, calls)
			table.remove(calls.start_callbacks).callback(false, "worker-lost")
		end, function(_, calls)
			helpers.assert_eq(calls.log_count("error", "lease preparation failed: worker-lost"), 1)
			helpers.assert_eq(calls.log_count("warn", "auto-recovery attempt"), 0)
		end)
	end)

	helpers.it("arms no new attempt when its fence settles", function()
		local armed = nil
		with_crossed_quit(nil, function(_, calls)
			calls.fail_generation()
			calls.phase = "fencing"
			newest_timer(calls):fire()
			armed = #calls.adapter_timers
		end, function(_, calls)
			calls.phase = "idle"
			calls.phase_listener("idle", nil)
		end, function(_, calls)
			helpers.assert_eq(#calls.adapter_timers, armed)
			helpers.assert_eq(calls.log_count("warn", "fresh-generation recovery"), 0)
		end)
	end)

	helpers.it("keeps the guardian question for the quit to end", function()
		local answer, ended = nil, 0
		with_crossed_quit({ guardian_status = "ready" }, function(_, calls, ports)
			ports.lease.probe_guardian_status = function(on_done)
				answer = on_done
				return { terminate = function() ended = ended + 1; return true end }
			end
			calls.fail_generation()
			helpers.assert_eq(type(answer), "function")
		end, function() answer("ready") end, function()
			helpers.assert_eq(ended, 1)
		end)
	end)
end)
