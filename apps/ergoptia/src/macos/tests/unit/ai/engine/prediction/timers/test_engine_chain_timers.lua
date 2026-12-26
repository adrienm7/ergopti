--- tests/unit/ai/engine/prediction/timers/test_engine_chain_timers.lua

--- ==============================================================================
--- MODULE: Prediction Engine Chain Timers
--- DESCRIPTION:
--- After an accepted prediction the engine asks for the next one: at the F16
--- signal through a zero-delay dispatch, or through a fallback timer when the
--- signal is missed. The two timers must never both ask, never outlive a reset,
--- and never leave a native timer running without an owner.
---
--- FEATURES & RATIONALE:
--- 1. The fallback and the dispatch share their ownership code, so each rule is
---    checked on the slot it protects: a swapped slot loses one of the timers.
--- 2. Native refusals go through the real scheduler; out-of-order deliveries go
---    through the scheduler port the engine accepts at M.init.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.prediction_engine_runtime_fixture")

--- Records the chained checks.
--- @param world table
--- @param during function|nil Runs inside each check with its guard.
--- @return table checks One { forced, guard, current } per check.
local function record_checks(world, during)
	local checks = {}
	world.engine.perform_check = function(forced, _, guard)
		checks[#checks + 1] = { forced = forced, guard = guard, current = guard() }
		if during then during(guard) end
	end
	return checks
end

--- Delivers the F16 signal the acceptance sends.
--- @param world table
--- @return boolean consumed
local function signal(world) return world.engine.handle_chain_signal(world.engine.KEYCODE_LLM_CHAIN) end

--- Arms the chain, and delivers F16 for the dispatch.
--- @param world table
--- @param kind string "fallback" or "dispatch".
local function arm(world, kind)
	helpers.assert_eq(world.engine.arm_chain(), true)
	if kind == "dispatch" then helpers.assert_eq(signal(world), true) end
end

local KINDS = { { kind = "fallback", index = 1 }, { kind = "dispatch", index = 2 } }





-- ================================
-- ================================
-- ======= 1/ The Two Paths =======
-- ================================
-- ================================

helpers.describe("prediction engine: the chained request", function()
	helpers.it("leaves through the fallback when the signal is missed", function()
		World.run({}, function(world)
			local checks = record_checks(world)
			arm(world, "fallback")
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(world.timers[1].delay, world.engine.CHAIN_FALLBACK_SEC)
			world.timers[1].fire()
			helpers.assert_eq(#checks, 1)
			helpers.assert_eq(checks[1].forced, true)
			world.assert_logged("warn", "Fallback chain triggered — F16 signal was missed.")
			helpers.assert_eq(world.engine.is_chain_pending(), false)
		end)
	end)

	helpers.it("leaves through the dispatch alone when the signal arrives", function()
		World.run({}, function(world)
			local checks = record_checks(world)
			arm(world, "dispatch")
			helpers.assert_eq(#world.timers, 2)
			helpers.assert_eq(world.timers[2].delay, 0)
			helpers.assert_eq({ world.timers[1].live, world.timers[2].live }, { false, true })
			world.timers[1].fire()
			helpers.assert_eq(#checks, 0, "the fallback was superseded")
			world.timers[2].fire()
			helpers.assert_eq(#checks, 1)
			helpers.assert_eq(checks[1].forced, true)
		end)
	end)

	helpers.it("asks once when the superseded fallback refuses to stop", function()
		World.run({}, function(world)
			local checks = record_checks(world)
			world.engine.arm_chain()
			world.stop_refused = true
			helpers.assert_eq(signal(world), true)
			world.assert_logged("error", "superseded chain fallback timer remains owned: false")
			world.timers[1].fire()
			helpers.assert_eq(#checks, 0, "the fallback that could not stop lost its authority")
			world.timers[2].fire()
			helpers.assert_eq(#checks, 1)
			world.stop_refused = false
			helpers.assert_eq(world.engine.reset(), true)
			helpers.assert_eq({ world.timers[1].live, world.timers[2].live }, { false, false },
				"both native timers are stopped by the retry")
		end)
	end)
end)

helpers.describe("prediction engine: the authority of a chained check", function()
	for _, case in ipairs(KINDS) do
		helpers.it("gives the " .. case.kind .. " check an authority that ends with it", function()
			World.run({}, function(world)
				local checks = record_checks(world)
				arm(world, case.kind)
				world.timers[case.index].fire()
				helpers.assert_eq(checks[1].current, true)
				helpers.assert_eq(checks[1].guard(), false)
				for _, line in ipairs(world.logs) do
					helpers.assert_true(line.level ~= "error", "unexpected error: " .. line.text)
				end
			end)
		end)

		helpers.it("ends the authority of a running " .. case.kind .. " check at user activity", function()
			World.run({}, function(world)
				local after_activity
				record_checks(world, function(guard)
					world.engine.start_timer(0.1)
					world.engine.revoke_for_activity()
					after_activity = guard()
				end)
				arm(world, case.kind)
				world.timers[case.index].fire()
				helpers.assert_eq(after_activity, false)
			end)
		end)

		helpers.it("ends the authority of a " .. case.kind .. " check whose native timer is still owed a stop", function()
			World.run({}, function(world)
				local checks = record_checks(world)
				arm(world, case.kind)
				world.stop_refused = true
				world.timers[case.index].fire()
				helpers.assert_eq(#checks, 1)
				helpers.assert_eq(checks[1].guard(), false)
				helpers.assert_eq(world.engine.reset(), false, "the native timer still runs")
				world.stop_refused = false
				helpers.assert_eq(world.engine.reset(), true)
				helpers.assert_eq(world.timers[case.index].live, false)
			end)
		end)

		helpers.it("sends no " .. case.kind .. " request once user activity revoked the chain", function()
			World.run({}, function(world)
				local checks = record_checks(world)
				arm(world, case.kind)
				world.engine.revoke_for_activity()
				world.timers[case.index].fire()
				helpers.assert_eq(#checks, 0)
			end)
		end)

		helpers.it("contains and names a " .. case.kind .. " check that raised", function()
			World.run({}, function(world)
				record_checks(world, function() error("CHAIN_CHECK_THROW") end)
				arm(world, case.kind)
				world.timers[case.index].fire()
				world.assert_logged_prefix("error", case.kind .. " timer business callback raised: ",
					"CHAIN_CHECK_THROW")
				helpers.assert_eq(world.engine.arm_chain(), true, "the next acceptance can chain")
			end)
		end)
	end
end)





-- ===================================
-- ===================================
-- ======= 2/ Exact Ownership ========
-- ===================================
-- ===================================

helpers.describe("prediction engine: chain timer ownership", function()
	for _, case in ipairs(KINDS) do
		helpers.it("refuses to arm again inside a running " .. case.kind .. " check", function()
			World.run({}, function(world)
				local nested
				record_checks(world, function() nested = world.engine.arm_chain() end)
				arm(world, case.kind)
				world.timers[case.index].fire()
				helpers.assert_eq(nested, false)
				world.assert_logged("error", "prior chain " .. case.kind .. " timer callback is still running.")
				helpers.assert_eq(#world.timers, case.index)
			end)
		end)

		for _, mode in ipairs({ "false", "throw" }) do
			helpers.it("keeps a " .. case.kind .. " whose stop answers " .. mode .. " for the next attempt", function()
				local port = World.manual_scheduler()
				World.run({ scheduler = port }, function(world)
					arm(world, case.kind)
					local handle = port.handles[case.index]
					port.cancel_mode = mode
					helpers.assert_eq(world.engine.arm_chain(), false)
					world.assert_logged_prefix("error", "prior chain " .. case.kind .. " timer remains owned: ",
						mode == "false" and "false" or "SCHEDULER_CANCEL_THROW")
					helpers.assert_eq(world.engine.is_chain_pending(), false)
					port.cancel_mode = nil
					helpers.assert_eq(world.engine.arm_chain(), true)
					helpers.assert_eq(handle.timer, nil, "the retry stopped the same timer")
				end)
			end)
		end

		helpers.it("asks for no stop of a " .. case.kind .. " that ended by itself", function()
			local port = World.manual_scheduler()
			World.run({ scheduler = port }, function(world)
				arm(world, case.kind)
				port.settle(port.handles[case.index])
				local before = port.cancels
				helpers.assert_eq(world.engine.arm_chain(), true)
				helpers.assert_eq(port.cancels, before)
			end)
		end)
	end
end)

helpers.describe("prediction engine: chain authority against late endings and deliveries", function()
	helpers.it("lets a check run after its native timer ended", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			local checks = record_checks(world)
			arm(world, "fallback")
			port.settle(port.handles[1])
			helpers.assert_eq(port.handles[1].fire(), true)
			helpers.assert_eq(checks[1].current, true)
		end)
	end)

	helpers.it("keeps the authority of a check whose native timer ends while it runs", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			local current
			record_checks(world, function(guard)
				port.settle(port.handles[1])
				current = guard()
			end)
			arm(world, "fallback")
			port.handles[1].fire()
			helpers.assert_eq(current, true)
		end)
	end)

	helpers.it("keeps the armed chain when the fallback it replaced is delivered late", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			local checks = record_checks(world)
			arm(world, "fallback")
			arm(world, "fallback")
			port.handles[1].fire()
			helpers.assert_eq(#checks, 0)
			port.handles[2].fire()
			helpers.assert_eq(#checks, 1)
			helpers.assert_eq(checks[1].current, true, "the replaced fallback must not take the new one's place away")
		end)
	end)

	helpers.it("runs one request for a dispatch delivered twice", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			local checks = record_checks(world)
			arm(world, "dispatch")
			helpers.assert_eq(port.handles[2].fire(), true)
			helpers.assert_eq(port.handles[2].fire(), false)
			helpers.assert_eq(#checks, 1)
		end)
	end)
end)

helpers.describe("prediction engine: superseded and revoked chains", function()
	helpers.it("answers false for a dispatch revoked before, revoked during, or that raised", function()
		for _, case in ipairs({ "before", "during", "raise" }) do
			local port = World.manual_scheduler()
			World.run({ scheduler = port }, function(world)
				record_checks(world, function()
					if case == "during" then world.engine.reset() end
					if case == "raise" then error("CHAIN_CHECK_THROW") end
				end)
				arm(world, "dispatch")
				if case == "before" then world.engine.revoke_for_activity() end
				helpers.assert_eq(port.handles[2].fire(), false, case)
			end)
		end
	end)

	helpers.it("answers false for a superseded fallback that could not stop", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			world.engine.arm_chain()
			port.cancel_mode = "false"
			helpers.assert_eq(signal(world), true)
			helpers.assert_eq(port.handles[1].fire(), false)
		end)
	end)

	helpers.it("reports a chain armed while the previous fallback was being stopped", function()
		World.run({}, function(world)
			world.engine.arm_chain()
			world.on_running = function() world.engine.arm_chain() end
			helpers.assert_eq(world.engine.arm_chain(), false)
			world.assert_logged("error",
				"prior chain fallback timer cleanup was superseded during native settlement.")
			helpers.assert_eq(#world.timers, 2, "the superseded attempt acquires nothing")
			helpers.assert_eq(world.timers[2].live, true, "the chain armed last is left alone")
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Refused Starts =========
-- ===================================
-- ===================================

helpers.describe("prediction engine: chain timers that do not start", function()
	helpers.it("gives up a fallback reset while it was being created", function()
		World.run({}, function(world)
			local checks = record_checks(world)
			local reset
			world.on_start = function() reset = world.engine.reset() end
			helpers.assert_eq(world.engine.arm_chain(), false)
			helpers.assert_eq(reset, false)
			world.assert_logged("error", "chain fallback timer acquisition is still unresolved.")
			helpers.assert_eq(world.timers[1].live, false)
			helpers.assert_eq(world.engine.is_chain_pending(), false)
			world.timers[1].fire()
			helpers.assert_eq(#checks, 0)
		end)
	end)

	helpers.it("runs nothing for a dispatch delivered while it is being created", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			local checks = record_checks(world)
			world.engine.arm_chain()
			port.on_after = function(handle) handle.fire() end
			signal(world)
			helpers.assert_eq(#checks, 0)
		end)
	end)

	helpers.it("keeps an uncommitted fallback it could not cancel for the next attempt", function()
		local port = World.manual_scheduler()
		port.commits, port.cancel_mode = false, "false"
		World.run({ scheduler = port }, function(world)
			helpers.assert_eq(world.engine.arm_chain(), false)
			port.commits, port.cancel_mode = nil, nil
			helpers.assert_eq(world.engine.arm_chain(), true)
			helpers.assert_eq(port.handles[1].timer, nil, "the native timer is not forgotten")
		end)
	end)

	helpers.it("rejects a fallback delivered before its arm committed", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			local checks = record_checks(world)
			world.state.suppress_rescan_keep_buffer = function()
				port.handles[1].fire()
				port.handles[1].fire()
				return true
			end
			helpers.assert_eq(world.engine.arm_chain(), false,
				"its one delivery is spent, so nothing would ask for the next prediction")
			helpers.assert_eq(#checks, 0)
			helpers.assert_eq(world.engine.is_chain_pending(), false)
			helpers.assert_eq(port.handles[1].timer, nil)
		end)
	end)

	helpers.it("rejects a fallback whose native timer ended before its arm committed", function()
		local port = World.manual_scheduler()
		World.run({ scheduler = port }, function(world)
			world.state.suppress_rescan_keep_buffer = function()
				port.settle(port.handles[1])
				return true
			end
			helpers.assert_eq(world.engine.arm_chain(), false, "a dead fallback cannot stand in for a missed signal")
			helpers.assert_eq(world.engine.is_chain_pending(), false)
		end)
	end)
end)

helpers.describe("prediction engine: chain timers the scheduler refuses", function()
	for _, refusal in ipairs({
		{ name = "is not committed", set = function(port) port.commits = false end },
		{ name = "cannot be observed", set = function(port) port.observer_mode = "false" end, detail = "false" },
		{ name = "raises when observed", set = function(port) port.observer_mode = "throw" end,
			detail = "SETTLEMENT_OBSERVER_THROW" },
	}) do
		helpers.it("cancels a fallback that " .. refusal.name, function()
			local port = World.manual_scheduler()
			World.run({ scheduler = port }, function(world)
				local checks = record_checks(world)
				refusal.set(port)
				helpers.assert_eq(world.engine.arm_chain(), false)
				helpers.assert_eq(port.cancels, 1)
				if refusal.detail then
					world.assert_logged_prefix("error",
						"fallback timer settlement observer was not accepted: ", refusal.detail)
				end
				port.handles[1].fire()
				helpers.assert_eq(#checks, 0)
				helpers.assert_eq(world.engine.is_chain_pending(), false)
			end)
		end)

		helpers.it("keeps the fallback as the only path when the dispatch " .. refusal.name, function()
			local port = World.manual_scheduler()
			World.run({ scheduler = port }, function(world)
				local checks = record_checks(world)
				world.engine.arm_chain()
				refusal.set(port)
				helpers.assert_eq(signal(world), true, "the internal signal is never typed")
				helpers.assert_eq(port.cancels, 1)
				if refusal.detail then
					world.assert_logged_prefix("error",
						"dispatch timer settlement observer was not accepted: ", refusal.detail)
				end
				port.handles[2].fire()
				helpers.assert_eq(#checks, 0)
				port.handles[1].fire()
				helpers.assert_eq(#checks, 1)
			end)
		end)
	end
end)
