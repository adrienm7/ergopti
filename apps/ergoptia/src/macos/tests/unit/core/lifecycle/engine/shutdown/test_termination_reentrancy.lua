--- tests/unit/core/lifecycle/engine/shutdown/test_termination_reentrancy.lua

--- ==============================================================================
--- MODULE: Controlled Termination Reentrancy
--- DESCRIPTION:
--- Settles stages from inside other stages: a capability that answers at once, a
--- callback delivered twice, a deadline that fires while a stage is announced, and
--- a lease request that raises after the transition it started went on.
---
--- FEATURES & RATIONALE:
--- 1. Native completions arrive in any order. Whatever the order, the teardown and
---    the last action each run once.
--- 2. A raised `true` is not a success: the protected calls return it as their
---    result, where it reads like one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.lifecycle.termination_world")

local FATAL = { "exit:fatal_exit", "fatal_exit(70)" }

local function raise_true() error(true) end

--- Counts one entry of a trace.
local function counted(trace, entry)
	local count = 0
	for _, value in ipairs(trace) do if value == entry then count = count + 1 end end
	return count
end

--- Makes the lease and the input drain settle inside their own request.
local function settle_first_stages(world)
	world.on.request_lease = function(_, settle) settle(true); return true end
	world.on.drain_input = function(settle) settle(); return true end
end

helpers.describe("termination reentrancy: answers of a pending teardown", function()
	for _, case in ipairs({
		{ "drained, accepted", function(settle) settle(true); return true end, true },
		{ "drained, then refused", function(settle) settle(true); return false end, true },
		{ "drained, then raising", function(settle) settle(true); error("late") end, true },
		{ "failed, accepted", function(settle) settle(false); return true end, false },
		{ "failed, then refused", function(settle) settle(false); return false end, false },
		{ "refused", function() return false end, false },
		{ "raising true", raise_true, false },
		{ "waiting", function() return true end, true },
	}) do
		helpers.it("tells its owner whether a log drain " .. case[1] .. " goes on: " .. tostring(case[3]), function()
			World.run(nil, function(coordinator, world)
				world.on.teardown = function() return true, "pending" end
				coordinator.request_reload("menu")
				world.settle("input")
				world.on.teardown = nil
				world.on.begin_drain = case[2]
				helpers.assert_eq(world.ready(true), case[3])
			end)
		end)
	end

	helpers.it("is no longer awaited while what remains of it runs", function()
		World.run(nil, function(coordinator, world)
			local stages = {}
			world.on.teardown = function()
				stages[#stages + 1] = coordinator.pending_stage()
				return true, #stages == 1 and "pending" or nil
			end
			coordinator.request_exit("quit")
			world.settle("input")
			world.ready(true)
			helpers.assert_eq(stages, { "local-teardown", "local-teardown" })
		end)
	end)

	helpers.it("answers a refusal delivered inside its own call with false", function()
		World.run(nil, function(coordinator, world)
			local answer
			world.on.teardown = function(_, ready) answer = ready(false, "server lost"); return true end
			coordinator.request_exit("quit")
			world.settle("input")
			helpers.assert_eq(answer, false)
		end)
	end)
end)

helpers.describe("termination reentrancy: readiness that nobody awaits", function()
	--- Delivers the teardown's readiness while its completion is being announced.
	local function deliver_late(world, record)
		world.on.record_stage = function(_, stage)
			if stage ~= "teardown_completed" then return end
			world.on.record_stage = nil
			record(world.ready(true))
		end
	end

	helpers.it("is refused and logged while the log is live", function()
		World.run(nil, function(coordinator, world)
			local answer
			deliver_late(world, function(value) answer = value end)
			coordinator.request_exit("quit")
			world.settle("lease")
			world.log = {}
			world.input()
			helpers.assert_eq(answer, false)
			World.assert_log(world, "warn Late local teardown readiness callback ignored.")
			helpers.assert_eq(counted(world.take(), "begin_drain()"), 1)
		end)
	end)

	helpers.it("is refused in silence once the log drains", function()
		World.run(nil, function(coordinator, world)
			coordinator.request_exit("quit")
			world.settle("input")
			world.log = {}
			helpers.assert_eq(world.ready(true), false)
			helpers.assert_eq(world.log, {})
			helpers.assert_eq(world.take(), {})
		end)
	end)

	helpers.it("ends the process when that line itself raises", function()
		World.run(nil, function(coordinator, world)
			local answer
			deliver_late(world, function(value) answer = value end)
			coordinator.request_exit("quit")
			world.settle("lease")
			world.log = {}
			world.on.log = function(level) if level == "warn" then error("sink closed") end end
			world.input()
			helpers.assert_eq(answer, false)
			World.assert_log(world, "error Local teardown readiness callback raised: ",
				"error Controlled exit could not complete its teardown (local teardown readiness callback raised: ")
			helpers.assert_contains(world.log[1], "sink closed")
			local trace = world.take()
			helpers.assert_eq(counted(trace, "exit:teardown_failed"), 1)
			helpers.assert_eq(counted(trace, "fatal_exit(70)"), 1)
			helpers.assert_eq(coordinator.is_pending(), false)
		end)
	end)
end)

helpers.describe("termination reentrancy: a lease request that raises after its fence", function()
	helpers.it("ends fatally, without a second teardown, once the log drain began", function()
		World.run(nil, function(coordinator, world)
			settle_first_stages(world)
			world.on.request_lease = function(_, settle) settle(true); error("late failure") end
			helpers.assert_eq(coordinator.request_exit("quit"), false)
			local trace = world.take()
			helpers.assert_eq(counted(trace, "teardown(exit)"), 1)
			helpers.assert_eq(counted(trace, "exit:teardown_attempt"), 1)
			helpers.assert_eq({ trace[#trace - 1], trace[#trace] }, FATAL)
		end)
	end)

	for _, case in ipairs({
		{ "completes", true, nil, "(lease request raised after exact fence: " },
		{ "fails too", false, "server lost", "; local teardown also failed: server lost)" },
	}) do
		helpers.it("keeps the awaited teardown, then names the causes when it " .. case[1], function()
			World.run(nil, function(coordinator, world)
				settle_first_stages(world)
				world.on.teardown = function() return true, "pending" end
				world.on.request_lease = function(_, settle) settle(true); error("late failure") end
				helpers.assert_eq(coordinator.request_reload("menu"), true)
				helpers.assert_eq(coordinator.is_pending(), true)
				world.on.teardown = nil
				world.log = {}
				world.take()
				helpers.assert_eq(world.ready(case[2], case[3]), false)
				helpers.assert_eq(counted(world.take(), "reload()"), 1)
				World.assert_log(world, case[4])
				helpers.assert_contains(world.log[1], "late failure")
				helpers.assert_eq(world.log[1]:find("also failed", 1, true) ~= nil, not case[2])
			end)
		end)
	end
end)

helpers.describe("termination reentrancy: a deadline inside a stage", function()
	for _, stage in ipairs({ "input_drained", "log_drained" }) do
		helpers.it("stops the transition it replaced at " .. stage, function()
			World.run(nil, function(coordinator, world)
				world.on.record_stage = function(_, name) if name == stage then world.timers[1].run() end end
				coordinator.request_reload("menu")
				world.settle(stage == "input_drained" and "lease" or "input")
				world[stage == "input_drained" and "input" or "drained"](true)
				local trace = world.take()
				helpers.assert_eq(trace[#trace], "reload()")
				helpers.assert_eq(counted(trace, "reload()"), 1)
				helpers.assert_eq(coordinator.is_pending(), false)
			end)
		end)
	end

	helpers.it("aborts nothing when the lease request it interrupts is refused", function()
		World.run(nil, function(coordinator, world)
			world.on.request_lease = function() world.timers[1].run(); return false end
			helpers.assert_eq(coordinator.request_reload("menu"), false)
			helpers.assert_eq(counted(world.trace, "reload:aborted"), 0)
			helpers.assert_eq(world.trace[#world.trace], "reload()")
		end)
	end)
end)

helpers.describe("termination reentrancy: one owner, one end", function()
	helpers.it("finalizes once when the drained log is reported again from the finalizer", function()
		World.run(nil, function(coordinator, world)
			world.on.finalize_teardown = function()
				if counted(world.trace, "finalize_teardown()") == 1 then world.drained(true) end
				return true
			end
			coordinator.request_reload("menu")
			world.settle("input")
			world.drained(true)
			helpers.assert_eq(counted(world.trace, "finalize_teardown()"), 1)
			helpers.assert_eq(counted(world.trace, "reload()"), 1)
		end)
	end)

	helpers.it("names the last action while the fatal exit is announced", function()
		World.run(nil, function(coordinator, world)
			local named
			world.on.mark_reload = function() return false end
			world.on.record_stage = function(_, stage)
				if stage == "fatal_exit" then named = coordinator.pending_stage() end
			end
			coordinator.request_reload("menu")
			world.settle("input")
			helpers.assert_eq(named, "terminal-action")
		end)
	end)

	helpers.it("captures one admission for a user exit, and reuses it over a pending reload", function()
		for _, before in ipairs({ false, true }) do
			local captures, token = 0, World.token()
			World.run({ admission = function() captures = captures + 1; return token end }, function(coordinator)
				if before then coordinator.request_reload("menu") end
				helpers.assert_eq(coordinator.request_user_exit("quit"), true)
				helpers.assert_eq(captures, 1)
				helpers.assert_eq(coordinator.pending_kind(), "exit")
			end)
		end
	end)

	helpers.it("answers false for a reload whose fence is refused inside its own request", function()
		World.run(nil, function(coordinator, world)
			world.on.request_lease = function(_, settle) settle(false); return true end
			helpers.assert_eq(coordinator.request_reload("menu"), false)
			helpers.assert_eq(counted(world.trace, "reload()"), 1)
		end)
	end)
end)

helpers.describe("termination reentrancy: a raised true", function()
	for _, case in ipairs({
		{ "request_lease", nil }, { "drain_input", "lease" }, { "teardown", "input" }, { "begin_drain", "input" },
		{ "finalize_teardown", "drained" },
	}) do
		helpers.it("does not count as the success of " .. case[1], function()
			World.run(nil, function(coordinator, world)
				world.on[case[1]] = raise_true
				helpers.assert_eq(coordinator.request_exit("quit"), case[2] ~= nil)
				if case[2] then world.settle(case[2]) end
				helpers.assert_eq(coordinator.is_pending(), false)
				helpers.assert_eq(counted(world.trace, "exit(0)"), 0)
			end)
		end)
	end

	helpers.it("does not count as a mark, a cleared mark or an exit-only teardown", function()
		World.run(nil, function(coordinator, world)
			world.on.mark_reload = raise_true
			coordinator.request_reload("menu")
			helpers.assert_eq(counted(world.settle("input"), "fatal_exit(70)"), 1)
		end)
		for _, name in ipairs({ "clear_reload", "teardown" }) do
			World.run(nil, function(coordinator, world)
				coordinator.request_reload("menu")
				world.settle("input")
				world.on[name] = raise_true
				helpers.assert_eq(coordinator.request_exit("quit"), false, name)
				helpers.assert_eq(counted(world.take(), "fatal_exit(70)"), 1, name)
			end)
		end
	end)
end)

return true
