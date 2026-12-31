--- tests/unit/platform/input/devices/test_hook_restart_policy.lua

--- ==============================================================================
--- MODULE: Restart Budget Of The Keyboard Hook
--- DESCRIPTION:
--- A hook that stopped by itself is started again a bounded number of times. The
--- cases follow the budget: what spends it, what earns it back, what the log
--- says of it, and that a hook which starts well and dies at once ends in the
--- same given-up state as one that never starts.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.platform.input_devices_fixture")
local Timings = require("core.timing.engine.timings")
local Supervisor = helpers.fresh_module("platform.input.hook_supervisor")

local BACKOFF = Supervisor.RESTART_BACKOFF_MS
local STABLE = Supervisor.STABLE_RESET_MS

--- A supervised hook a case drives: `restart` answers each attempt.
local function session(restart)
	local s = { now = 0, running = true, recovering = false, stop = nil, restarts = 0, restored = 0 }
	s.supervisor = Supervisor.new({
		hook = {
			isRunning = function() return s.running end,
			isRecovering = function() return s.recovering end,
			last_stop = function() return s.stop end,
		},
		now_ms = function() return s.now end,
		restart = function()
			s.restarts = s.restarts + 1
			return restart(s)
		end,
		restored = function()
			s.restored = s.restored + 1
			if s.on_restored then s.on_restored() end
		end,
	})
	return s
end

local function starts(s) s.running = true; return true end
local function refuses() return false, "device busy" end

--- Polls after a pause and returns the state.
local function poll_after(s, pause)
	s.now = s.now + pause
	return s.supervisor.poll()
end

--- Stops the hook and waits out the pause of its next attempt.
local function die_and_retry(s, attempt)
	s.running = false
	helpers.assert_eq(s.supervisor.poll(), "waiting", "the stop schedules attempt " .. attempt)
	return poll_after(s, BACKOFF[attempt])
end

--- The lines one poll writes.
local function lines_of(s, pause)
	return Fixture.log_lines(function() poll_after(s, pause) end)
end

helpers.describe("hook restart policy: a hook that starts and dies at once", function()
	helpers.it("gives up once every restart was spent, as the budget promises", function()
		Supervisor._reset_lifetime_for_test()
		local s = session(starts)
		for attempt = 1, #BACKOFF do
			helpers.assert_eq(die_and_retry(s, attempt), "restarted")
		end
		s.running = false
		helpers.assert_eq(s.supervisor.poll(), "exhausted", "the next stop finds no pause left to wait")
		helpers.assert_eq(poll_after(s, STABLE * 2), "exhausted", "and time alone brings nothing back")
		helpers.assert_eq(s.restarts, #BACKOFF, "no attempt beyond the budget")
		helpers.assert_eq(Supervisor.lifetime(),
			{ outages = #BACKOFF + 1, restarts = #BACKOFF, exhausted = 1 })
	end)
end)

helpers.describe("hook restart policy: the pauses", function()
	helpers.it("doubles the configured first pause at each configured attempt", function()
		helpers.assert_eq(#BACKOFF, Timings.count("adapters", "hook_restart_attempts"))
		helpers.assert_eq(BACKOFF[1], Timings.ms("adapters", "hook_restart_first_backoff_ms"))
		for attempt = 2, #BACKOFF do
			helpers.assert_eq(BACKOFF[attempt], 2 * BACKOFF[attempt - 1], "pause " .. attempt)
		end
		helpers.assert_eq(STABLE, Timings.ms("adapters", "hook_restart_stable_ms"))
	end)

	helpers.it("waits the whole pause of each failed attempt, then retries at its last millisecond", function()
		local s = session(refuses)
		s.running = false
		helpers.assert_eq(s.supervisor.poll(), "waiting")
		for attempt = 1, #BACKOFF do
			helpers.assert_eq(poll_after(s, BACKOFF[attempt] - 1), "waiting", "pause " .. attempt .. " is not over")
			helpers.assert_eq(s.restarts, attempt - 1, "nothing was tried during pause " .. attempt)
			helpers.assert_eq(poll_after(s, 1), attempt < #BACKOFF and "waiting" or "exhausted", "attempt " .. attempt)
			helpers.assert_eq(s.supervisor.attempts(), attempt, "each attempt is counted")
		end
	end)

	helpers.it("counts one outage and one spent budget however often it is polled", function()
		Supervisor._reset_lifetime_for_test()
		local s = session(refuses)
		s.running = false
		s.supervisor.poll()
		for attempt = 1, #BACKOFF do poll_after(s, BACKOFF[attempt]) end
		for _ = 1, 3 do helpers.assert_eq(poll_after(s, STABLE), "exhausted") end
		helpers.assert_eq(s.restarts, #BACKOFF, "a given-up hook is left alone")
		helpers.assert_eq(Supervisor.lifetime(), { outages = 1, restarts = 0, exhausted = 1 })
	end)
end)

helpers.describe("hook restart policy: what counts as running", function()
	helpers.it("leaves a hook that is recovering by itself alone", function()
		local s = session(starts)
		s.running, s.recovering = false, true
		helpers.assert_eq(poll_after(s, STABLE), "running")
		helpers.assert_eq(s.restarts, 0)
	end)

	helpers.it("forgets an outage the hook ended by itself", function()
		local s = session(starts)
		s.running = false
		helpers.assert_eq(s.supervisor.poll(), "waiting")
		s.running = true
		helpers.assert_eq(poll_after(s, BACKOFF[1]), "running")
		s.running = false
		helpers.assert_eq(s.supervisor.poll(), "waiting", "a later stop waits its own pause")
		helpers.assert_eq(s.restarts, 0)
	end)

	helpers.it("believes a restart only when it says yes and the hook runs", function()
		local answers = {
			{ "a start that says yes for a hook that is down", function() return true end },
			{ "a start that only answers something truthy", function(s) s.running = true; return "started" end },
			{ "a refused start", refuses },
			{ "a start that raises", function() error("no such device") end },
		}
		for _, answer in ipairs(answers) do
			local s = session(answer[2])
			s.running = false
			s.supervisor.poll()
			helpers.assert_eq(poll_after(s, BACKOFF[1]), "waiting", answer[1] .. " is a failed attempt")
			helpers.assert_eq(s.supervisor.attempts(), 1, answer[1])
			helpers.assert_eq(s.restored, 0, answer[1] .. ": nobody is told of a restart")
		end
	end)

	helpers.it("tells once that the hook runs again, and keeps it when the one told fails", function()
		for _, fails in ipairs({ false, true }) do
			local s = session(starts)
			if fails then s.on_restored = function() error("no display", 0) end end
			local state
			s.running = false
			s.supervisor.poll()
			local lines = Fixture.log_lines(function() state = poll_after(s, BACKOFF[1]) end)
			helpers.assert_eq({ state, s.restored, s.running }, { "restarted", 1, true })
			helpers.assert_eq(#lines, fails and 2 or 1)
			if fails then helpers.assert_contains(tostring(lines[2].text or lines[2]), "no display") end
			helpers.assert_eq(s.supervisor.poll(), "running")
		end
	end)

	helpers.it("restarts a hook that recorded no cause for its stop", function()
		local s = session(starts)
		helpers.assert_eq(die_and_retry(s, 1), "restarted")
	end)
end)

helpers.describe("hook restart policy: the budget comes back", function()
	--- The attempts counted when the hook dies `held` after its first restart.
	local function attempts_after(held)
		local s = session(starts)
		die_and_retry(s, 1)
		s.now, s.running = s.now + held, false
		s.supervisor.poll()
		return s.supervisor.attempts()
	end

	helpers.it("only for a restart that held for the whole stable time", function()
		helpers.assert_eq(attempts_after(STABLE - 1), 1, "one millisecond short is not stable")
		helpers.assert_eq(attempts_after(STABLE), 0, "the stable time restores the budget")
	end)

	helpers.it("never for an outage whose restarts all failed", function()
		local s = session(refuses)
		s.running = false
		s.supervisor.poll()
		poll_after(s, BACKOFF[1])
		s.running = true
		helpers.assert_eq(poll_after(s, 1), "running", "the hook came back by itself")
		s.now, s.running = s.now + STABLE, false
		helpers.assert_eq(s.supervisor.poll(), "waiting")
		helpers.assert_eq(s.supervisor.attempts(), 1, "no restart held")
	end)

	helpers.it("never for the time since a restart that ended long ago", function()
		local s = session(starts)
		die_and_retry(s, 1)
		s.running = false
		s.supervisor.poll()
		s.running = true
		poll_after(s, STABLE)
		s.running = false
		s.supervisor.poll()
		helpers.assert_eq(s.supervisor.attempts(), 1, "the first restart held no time at all")
	end)
end)

helpers.describe("hook restart policy: what the log says", function()
	helpers.it("names the cause of the stop, by its detail when there is one", function()
		local causes = {
			{ { reason = "capture_retired", detail = "watchdog refused" }, "watchdog refused" },
			{ { reason = "capture_retired" }, "capture_retired" },
			{ nil, "no cause recorded" },
		}
		for _, cause in ipairs(causes) do
			local s = session(starts)
			s.running, s.stop = false, cause[1]
			local lines = lines_of(s, 0)
			helpers.assert_eq(#lines, 1)
			helpers.assert_eq(lines[1].level, "error")
			helpers.assert_contains(lines[1].text, cause[2])
			helpers.assert_contains(lines[1].text, string.format("%.1f s", BACKOFF[1] / 1000), "the pause, in seconds")
			helpers.assert_contains(lines[1].text, "attempt 1 of " .. #BACKOFF, "the attempt it announces")
		end
	end)

	helpers.it("names why an attempt failed and when the next one comes", function()
		local failures = { { refuses, "device busy" }, { function() return false end, "start refused" },
			{ function() error("ioctl lost", 0) end, "raised: ioctl lost" } }
		for _, failure in ipairs(failures) do
			local s = session(failure[1])
			s.running = false
			s.supervisor.poll()
			local lines = lines_of(s, BACKOFF[1])
			helpers.assert_eq(#lines, 1)
			helpers.assert_eq(lines[1].level, "error")
			helpers.assert_contains(lines[1].text, failure[2])
			helpers.assert_contains(lines[1].text, string.format("%.1f s", BACKOFF[2] / 1000))
			helpers.assert_contains(lines[1].text, "(2 of " .. #BACKOFF)
		end
	end)

	helpers.it("says once that it gives up, with the last cause", function()
		local s = session(refuses)
		s.running = false
		s.supervisor.poll()
		for attempt = 1, #BACKOFF - 1 do poll_after(s, BACKOFF[attempt]) end
		local last = lines_of(s, BACKOFF[#BACKOFF])
		helpers.assert_eq(#last, 1)
		helpers.assert_eq(last[1].level, "error")
		helpers.assert_contains(last[1].text, "device busy")
		helpers.assert_contains(last[1].text, tostring(#BACKOFF))
		helpers.assert_eq(#lines_of(s, STABLE), 0, "a given-up hook fills no log")
	end)

	helpers.it("says it gives up on restarts that never hold, with the cause of the last stop", function()
		local s = session(starts)
		for attempt = 1, #BACKOFF do die_and_retry(s, attempt) end
		s.running, s.stop = false, { reason = "emergency_stop" }
		local last = lines_of(s, 0)
		helpers.assert_eq(#last, 1)
		helpers.assert_eq(last[1].level, "error")
		helpers.assert_contains(last[1].text, "emergency_stop")
		helpers.assert_contains(last[1].text, tostring(#BACKOFF))
	end)

	helpers.it("reports a restart, and the budget its stability restored", function()
		local s = session(starts)
		s.running = false
		s.supervisor.poll()
		local restarted = lines_of(s, BACKOFF[1])
		helpers.assert_eq(#restarted, 1)
		helpers.assert_eq(restarted[1].level, "success")
		helpers.assert_contains(restarted[1].text, "1 of " .. #BACKOFF)
		s.running = false
		local next_outage = lines_of(s, STABLE)
		helpers.assert_eq(#next_outage, 2)
		helpers.assert_eq(next_outage[1].level, "info")
		helpers.assert_contains(next_outage[1].text, string.format("%.0f s", STABLE / 1000), "how long it held")
		helpers.assert_eq(next_outage[2].level, "error")
	end)
end)

helpers.describe("hook restart policy: the ports it needs", function()
	--- Complete options, one of them replaced.
	local function options_with(field, value)
		local nothing = function() end
		local options = { restart = nothing, now_ms = nothing, restored = nothing,
			hook = { isRunning = nothing, isRecovering = nothing, last_stop = nothing } }
		if options[field] then options[field] = value else options.hook[field] = value end
		return options
	end

	helpers.it("refuses an incomplete set, naming the port and the caller", function()
		local refusals = { { "options", nil }, { "options", "hook" } }
		for _, field in ipairs({ "hook", "isRunning", "isRecovering", "last_stop", "restart", "now_ms", "restored" }) do
			refusals[#refusals + 1] = { field, options_with(field, nil) }
			refusals[#refusals + 1] = { field, options_with(field, true) }
		end
		for index = 1, #refusals do
			local field, options = refusals[index][1], refusals[index][2]
			local accepted, failure = pcall(function()
				local supervisor = Supervisor.new(options)
				return supervisor
			end)
			helpers.assert_eq(accepted, false, field .. " is required")
			helpers.assert_contains(failure, field, "the refusal names the port")
			helpers.assert_contains(failure, "test_hook_restart_policy.lua:", "the refusal points at the caller")
		end
	end)

	helpers.it("hands out lifetime figures nobody can alter", function()
		Supervisor._reset_lifetime_for_test()
		Supervisor.lifetime().outages = 7
		helpers.assert_eq(Supervisor.lifetime(), { outages = 0, restarts = 0, exhausted = 0 })
	end)

	helpers.it("starts a process with nothing recorded", function()
		helpers.assert_eq(helpers.fresh_module("platform.input.hook_supervisor").lifetime(),
			{ outages = 0, restarts = 0, exhausted = 0 })
	end)
end)
