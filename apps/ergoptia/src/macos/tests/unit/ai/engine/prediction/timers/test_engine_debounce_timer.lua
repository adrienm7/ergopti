--- tests/unit/ai/engine/prediction/timers/test_engine_debounce_timer.lua

--- ==============================================================================
--- MODULE: Prediction Engine Debounce Timer
--- DESCRIPTION:
--- The timer between a completed word and the prediction request: which delay it
--- waits, what turns it off, what its check may still do once the user acted,
--- and how a request held by the rate floor is asked for again. Drives the real
--- engine on the real scheduler over native timer doubles.
---
--- FEATURES & RATIONALE:
--- 1. The delay is asserted on the native timer, so every unit conversion between
---    the setting (seconds), the plan (milliseconds) and the timer is covered.
--- 2. The authority a check receives (its continuation guard) is asked for at the
---    moments the pipeline asks for it: during the check and after it returned.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.prediction_engine_runtime_fixture")
local Json = require("core.text.engine.json")

--- Reads the live-mode debounce the three drivers share.
--- @return number seconds
local function live_debounce_sec()
	local file = assert(io.open(helpers.shared("ai/data/live.json"), "r"))
	local text = file:read("a")
	file:close()
	return Json.decode(text).debounce_ms / 1000
end

--- Replaces the check the timer runs with a recorder.
--- @param world table
--- @param during function|nil Runs inside the check with its continuation guard.
--- @return table checks One { forced, profile, guard, current } per check.
local function record_checks(world, during)
	local checks = {}
	world.engine.perform_check = function(forced, profile, guard)
		checks[#checks + 1] = { forced = forced, profile = profile, guard = guard, current = guard() }
		if during then during(guard) end
	end
	return checks
end





-- ================================
-- ================================
-- ======= 1/ The Setting =========
-- ================================
-- ================================

helpers.describe("prediction engine: the debounce setting", function()
	helpers.it("admits 50 ms to 10 s, rounded to the millisecond, and never (-1)", function()
		World.run({}, function(world)
			for _, seconds in ipairs({ 0.05, 0.0496, 1, 10, 10.0004, -1 }) do
				helpers.assert_eq(world.engine.set_llm_debounce(seconds), true, tostring(seconds))
				helpers.assert_eq(world.setting("llm_debounce"), seconds)
				world.assert_logged("debug", string.format("Inactivity timer delay updated: %.3fs.", seconds))
			end
		end)
	end)

	helpers.it("refuses anything else and keeps the delay in force", function()
		World.run({}, function(world)
			helpers.assert_eq(world.engine.set_llm_debounce(0.4), true)
			for _, case in ipairs({
				{ value = 0.0494, reason = "below_minimum" },
				{ value = 10.0006, reason = "above_maximum" },
				{ value = "0.5", reason = "wrong_type" },
			}) do
				helpers.assert_eq(world.engine.set_llm_debounce(case.value), false)
				world.assert_logged("error", "Debounce '" .. case.value .. "' refused (" .. case.reason .. ").")
			end
			helpers.assert_eq(world.engine.set_llm_debounce(0 / 0), false)
			helpers.assert_eq(world.setting("llm_debounce"), 0.4)
		end)
	end)

	helpers.it("withdraws the timer already waiting with the previous delay", function()
		World.run({}, function(world)
			helpers.assert_eq(world.engine.start_timer_word_end(), true)
			helpers.assert_eq(world.engine.set_llm_debounce(0.6), true)
			helpers.assert_eq(world.timers[1].live, false)
			helpers.assert_eq(world.engine.start_timer_word_end(), true)
			helpers.assert_eq(world.timers[2].delay, 0.6)
		end)
	end)

	helpers.it("reports a change whose waiting timer could not be stopped", function()
		World.run({}, function(world)
			world.engine.start_timer_word_end()
			world.stop_refused = true
			helpers.assert_eq(world.engine.set_llm_debounce(0.6), false)
			world.assert_logged("error",
				"Debounce update rejected because the active timer could not be stopped.")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ The Delay ===========
-- ================================
-- ================================

helpers.describe("prediction engine: the delay a completed word waits", function()
	helpers.it("waits the configured debounce", function()
		World.run({ defaults = { llm_debounce = 0.45 } }, function(world)
			helpers.assert_eq(world.engine.start_timer_word_end(), true)
			helpers.assert_eq(world.timers[1].delay, 0.45)
			helpers.assert_eq(world.timers[1].live, true)
			world.assert_logged("trace", "Inactivity timer started (debounce: 0.450s).")
			helpers.assert_eq(world.engine.has_pending_work(), true, "user activity must now cancel it")
		end)
	end)

	helpers.it("waits nothing when a word end is instant", function()
		World.run({}, function(world)
			world.engine.set_llm_instant_on_word_end(true)
			helpers.assert_eq(world.engine.start_timer_word_end(), true)
			helpers.assert_eq(world.timers[1].delay, 0)
			world.assert_logged("trace", "Inactivity timer started (override: 0.000s).")
		end)
	end)

	helpers.it("waits the delay a caller gives instead of the debounce", function()
		World.run({}, function(world)
			helpers.assert_eq(world.engine.start_timer(0.125), true)
			helpers.assert_eq(world.timers[1].delay, 0.125)
			world.assert_logged("trace", "Inactivity timer started (override: 0.125s).")
		end)
	end)

	helpers.it("arms nothing when the debounce is never", function()
		World.run({}, function(world)
			world.engine.set_llm_debounce(-1)
			world.logs = {}
			helpers.assert_eq(world.engine.start_timer_word_end(), false)
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(world.logs, {}, "a trigger the user turned off is no failure")
			helpers.assert_eq(world.engine.has_pending_work(), false)
		end)
	end)

	helpers.it("waits live mode's own delay while it is on, even when the debounce is never", function()
		World.run({ profiles = { live = { id = "live", label = "Live" } } }, function(world)
			world.engine.set_llm_debounce(-1)
			helpers.assert_eq(world.engine.start_live_prompt("live"), true)
			helpers.assert_eq(world.engine.start_timer_word_end(), true)
			helpers.assert_eq(world.timers[1].delay, live_debounce_sec())
			helpers.assert_eq(world.engine.stop_live_prompt("test", true), true)
			helpers.assert_eq(world.engine.start_timer_word_end(), false, "never applies again without live mode")
		end)
	end)

	helpers.it("arms nothing while the AI is off", function()
		World.run({ defaults = { llm_enabled = false } }, function(world)
			helpers.assert_eq(world.engine.start_timer_word_end(), false)
			helpers.assert_eq(world.engine.start_timer(0.1), false)
			helpers.assert_eq(#world.timers, 0)
		end)
	end)

	helpers.it("contains a delay the plan refuses", function()
		World.run({}, function(world)
			helpers.assert_eq(world.engine.start_timer(-0.5), false)
			helpers.assert_eq(#world.timers, 0)
			world.assert_logged_prefix("error", "Debounce plan refused the keystroke: ",
				"the override delay must be a non-negative finite number")
		end)
	end)

	helpers.it("arms nothing for a pause that lands while the start is admitted", function()
		World.run({}, function(world)
			local asked = 0
			world.engine.set_runtime_guard(function()
				asked = asked + 1
				return asked == 1
			end)
			helpers.assert_eq(world.engine.start_timer(0.1), false)
			helpers.assert_eq(#world.timers, 0)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ The Check ===========
-- ================================
-- ================================

helpers.describe("prediction engine: the check a debounce runs", function()
	helpers.it("is unforced, names no profile, and loses its authority once it returned", function()
		World.run({}, function(world)
			local checks = record_checks(world)
			world.engine.start_timer(0.1)
			world.timers[1].fire()
			helpers.assert_eq(#checks, 1)
			helpers.assert_eq(checks[1].forced, false)
			helpers.assert_eq(checks[1].profile, nil)
			helpers.assert_eq(checks[1].current, true)
			helpers.assert_eq(checks[1].guard(), false)
			helpers.assert_eq(#world.timers, 1, "a finished check arms nothing by itself")
			for _, line in ipairs(world.logs) do
				helpers.assert_true(line.level ~= "error", "unexpected error: " .. line.text)
			end
		end)
	end)

	helpers.it("sends the prediction request of a completed word", function()
		World.run({}, function(world)
			world.engine.start_timer_word_end()
			world.timers[1].fire()
			helpers.assert_eq(#world.fetches, 1)
			helpers.assert_eq(world.fetches[1].forced, false)
		end)
	end)

	helpers.it("sends nothing once user activity revoked it", function()
		World.run({}, function(world)
			local checks = record_checks(world)
			world.engine.start_timer(0.1)
			world.engine.revoke_for_activity()
			world.timers[1].fire()
			helpers.assert_eq(#checks, 0)
		end)
	end)

	helpers.it("loses its authority as soon as user activity interrupts it", function()
		World.run({}, function(world)
			local after_activity
			record_checks(world, function(guard)
				world.engine.revoke_for_activity()
				after_activity = guard()
			end)
			world.engine.start_timer(0.1)
			world.timers[1].fire()
			helpers.assert_eq(after_activity, false)
		end)
	end)
end)

helpers.describe("prediction engine: a debounce check stopped or failed while it runs", function()
	helpers.it("cannot be stopped while it runs, and is told so", function()
		World.run({}, function(world)
			local stopped, after_stop
			record_checks(world, function(guard)
				stopped = world.engine.stop_timer()
				after_stop = guard()
			end)
			world.engine.start_timer(0.1)
			world.timers[1].fire()
			helpers.assert_eq(stopped, false)
			helpers.assert_eq(after_stop, false, "the refused stop still revokes the check")
			world.assert_logged("error", "Inactivity timer callback is still running.")
			helpers.assert_eq(world.engine.stop_timer(), true, "and it is settled once it returned")
		end)
	end)

	-- The native layer may refuse the stop that precedes the check: the check is
	-- over, but the native timer is still owed a stop.
	helpers.it("keeps the native timer owned until its stop succeeds, without giving authority back", function()
		World.run({}, function(world)
			local checks = record_checks(world)
			world.engine.start_timer(0.1)
			world.stop_refused = true
			world.timers[1].fire()
			helpers.assert_eq(#checks, 1)
			helpers.assert_eq(checks[1].current, true)
			helpers.assert_eq(checks[1].guard(), false)
			helpers.assert_eq(world.engine.stop_timer(), false)
			world.stop_refused = false
			helpers.assert_eq(world.engine.stop_timer(), true)
			helpers.assert_eq(world.timers[1].live, false, "the retry reaches the native timer")
		end)
	end)

	helpers.it("reports a check that raised and leaves the next one possible", function()
		World.run({}, function(world)
			record_checks(world, function() error("CHECK_THROW") end)
			world.engine.start_timer(0.1)
			world.timers[1].fire()
			world.assert_logged_prefix("error", "Inactivity debounce check raised: ", "CHECK_THROW")
			world.assert_logged_prefix("error", "Inactivity debounce check raised: ",
				"nothing retries it, so the user simply never sees one.")
			local checks = record_checks(world)
			helpers.assert_eq(world.engine.start_timer(0.1), true)
			world.timers[2].fire()
			helpers.assert_eq(#checks, 1)
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 4/ The Rate Floor Deferral =======
-- ==========================================
-- ==========================================

helpers.describe("prediction engine: a check held by the rate floor", function()
	--- Sends one request, then holds the next automatic one for a 2 s interval.
	--- @param world table
	--- @param profile string|nil Label the held request carries.
	local function hold_request(world, profile)
		world.engine.set_llm_min_request_interval(2)
		world.engine.perform_check(true)
		world.state.buffer = "hello world, again "
		world.now = world.now + 0.5
		world.engine.perform_check(false, profile)
		helpers.assert_eq(#world.fetches, 1, "the interval holds the automatic request")
	end

	helpers.it("runs again for the remainder with the label it was asked with", function()
		World.run({}, function(world)
			hold_request(world, "Held")
			helpers.assert_eq(world.timers[1].delay, 1.5)
			-- Delivered early: the check defers itself again from inside the callback.
			world.now = world.now + 0.5
			world.timers[1].fire()
			helpers.assert_eq(#world.timers, 2)
			helpers.assert_eq(world.timers[2].delay, 1)
			helpers.assert_eq(world.timers[2].live, true)
			world.now = world.now + 1
			world.timers[2].fire()
			helpers.assert_eq(#world.fetches, 2)
			world.fetches[2].on_success({ { to_type = "again", nw = "again", deletes = 0 } }, 1, true, false)
			helpers.assert_eq(world.shown[1].info_bar, "backend-model — Ollama 🦙 — Held")
			helpers.assert_eq(#world.timers, 2, "a request that left is not armed again")
		end)
	end)

	helpers.it("forwards the label once, not to the next unrelated check", function()
		World.run({}, function(world)
			hold_request(world, "Held")
			local checks = record_checks(world)
			world.timers[1].fire()
			world.engine.start_timer(0.1)
			world.timers[2].fire()
			helpers.assert_eq({ checks[1].profile, checks[2].profile, #checks }, { "Held", nil, 2 })
		end)
	end)

	helpers.it("is abandoned, label included, when its timer cannot be armed again", function()
		World.run({}, function(world)
			hold_request(world, "Held")
			world.start_refused = true
			world.timers[1].fire()
			world.assert_logged("error", "Rate-limit deferral timer did not commit; request abandoned.")
			world.start_refused = false
			local checks = record_checks(world)
			world.engine.start_timer(0.1)
			world.timers[#world.timers].fire()
			helpers.assert_eq(#checks, 1)
			helpers.assert_eq(checks[1].profile, nil)
		end)
	end)

	for _, case in ipairs({
		{ name = "user activity revoked it", during = function(world) world.engine.revoke_for_activity() end },
		{ name = "it raised", during = function() error("AFTER_DEFERRAL_THROW") end },
	}) do
		helpers.it("is not armed again when " .. case.name .. " after the deferral", function()
			World.run({}, function(world)
				hold_request(world)
				local perform_check = world.engine.perform_check
				world.engine.perform_check = function(...)
					perform_check(...)
					case.during(world)
				end
				world.timers[1].fire()
				helpers.assert_eq(#world.timers, 1)
				helpers.assert_eq(#world.fetches, 1)
			end)
		end)
	end
end)
