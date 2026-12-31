--- tests/unit/core/lifecycle/engine/shutdown/test_termination_failures.lua

--- ==============================================================================
--- MODULE: Controlled Termination Failures
--- DESCRIPTION:
--- Breaks each stage that follows the lease fence and pins how the process still
--- ends: a native reload, or the fatal status, with the exact stages before it.
---
--- FEATURES & RATIONALE:
--- 1. After the fence the remaps are gone and owners are stopping: no failure may
---    leave the process alive, or run the teardown a second time.
--- 2. An exit must win over a reload at every stage, and a user's quit must end
---    even when nothing answers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.lifecycle.termination_world")

local FATAL = { "exit:fatal_exit", "fatal_exit(70)" }

--- Returns the last entries of a trace.
local function tail(trace, count)
	return table.move(trace, #trace - count + 1, #trace, 1, {})
end

local function counted(trace, entry)
	local count = 0
	for _, value in ipairs(trace) do if value == entry then count = count + 1 end end
	return count
end

helpers.describe("termination failures: after the fence", function()
	for _, case in ipairs({
		{ "refused", function() return false end }, { "answered with something else", function() return "started" end },
		{ "raised", function() error("no drain") end },
	}) do
		helpers.it("tears down once, then exits fatally, when the input drain is " .. case[1], function()
			World.run(nil, function(coordinator, world)
				world.on.drain_input = case[2]
				coordinator.request_exit("quit")
				world.take()
				world.lease(true)
				helpers.assert_eq(world.take(), { "exit:lease_fenced", "exit:input_drain_started", "drain_input()",
					"exit:teardown_attempt", "teardown(exit)", "exit:teardown_completed", FATAL[1], FATAL[2] })
				world.input()
				helpers.assert_eq(world.take(), {})
				helpers.assert_eq(coordinator.is_pending(), false)
			end)
		end)
	end

	helpers.it("answers false when a synchronous fence leads to the fatal exit", function()
		World.run(nil, function(coordinator, world)
			world.on.request_lease = function(_, settle) settle(true); return true end
			world.on.drain_input = function() return false end
			helpers.assert_eq(coordinator.request_exit("quit"), false)
		end)
	end)

	helpers.it("answers true while a synchronous fence waits on a later stage", function()
		for _, stage in ipairs({ "drain_input", "teardown", "begin_drain" }) do
			World.run(nil, function(coordinator, world)
				world.on.request_lease = function(_, settle) settle(true); return true end
				world.on.drain_input = function(settle) settle(); return true end
				if stage == "drain_input" then world.on.drain_input = nil end
				if stage == "teardown" then world.on.teardown = function() return true, "pending" end end
				helpers.assert_eq(coordinator.request_exit("quit"), true, stage)
				helpers.assert_eq(coordinator.is_pending(), true, stage)
			end)
		end
	end)

	helpers.it("exits fatally when the request raises after the exact fence", function()
		World.run(nil, function(coordinator, world)
			world.on.request_lease = function(_, settle) settle(true); error("late failure") end
			helpers.assert_eq(coordinator.request_exit("quit"), false)
			local trace = world.take()
			helpers.assert_eq(counted(trace, "teardown(exit)"), 1)
			helpers.assert_eq(tail(trace, 2), FATAL)
			helpers.assert_eq(coordinator.is_pending(), false)
		end)
	end)
end)

helpers.describe("termination failures: between the fence and the teardown", function()
	helpers.it("exits fatally when the fence cannot be logged", function()
		World.run(nil, function(coordinator, world)
			coordinator.request_exit("quit")
			world.on.log = function(level) if level == "info" then error("sink closed") end end
			world.take()
			world.lease(true)
			helpers.assert_eq(world.take(), { "exit:lease_fenced", "exit:teardown_attempt", "teardown(exit)",
				"exit:teardown_completed", FATAL[1], FATAL[2] })
		end)
	end)

	helpers.it("exits fatally when the publication is revoked at the fence, or before the last action", function()
		for _, case in ipairs({
			{ "lease", { "exit:lease_fenced", "exit:teardown_attempt", "teardown(exit)", "exit:teardown_completed", FATAL[1], FATAL[2] } },
			{ "drained", { "exit:log_drained", FATAL[1], FATAL[2] } },
		}) do
			local token = World.token()
			World.run({ admission = function() return token end }, function(coordinator, world)
				coordinator.request_exit("quit")
				if case[1] == "drained" then world.settle("input") end
				world.take()
				token.live = false
				world[case[1]](true)
				helpers.assert_eq(world.take(), case[2])
				helpers.assert_eq(token.aborts, 0)
			end)
		end
	end)

	for _, case in ipairs({
		{ "is refused", function() return false end }, { "raises", function() error("store closed") end },
	}) do
		helpers.it("exits fatally, torn down, when the reload mark " .. case[1], function()
			World.run(nil, function(coordinator, world)
				world.on.mark_reload = case[2]
				coordinator.request_reload("menu")
				world.lease(true)
				world.take()
				world.input()
				helpers.assert_eq(world.take(), { "reload:input_drained", "mark_reload(false)", "reload:teardown_attempt",
					"teardown(reload)", "reload:teardown_completed", "reload:fatal_exit", "fatal_exit(70)" })
				helpers.assert_eq(world.timers[1].stops, 1)
			end)
		end)
	end
end)

helpers.describe("termination failures: local teardown", function()
	local refusals = {
		{ "is refused", function() return false, nil end, "false" },
		{ "answers something else", function() return "done" end, "done" },
		{ "is pending without being accepted", function() return false, "pending" end, "false" },
		{ "raises", function() error("tap stuck") end, "tap stuck" },
		{ "settles as failed inside its call", function(_, ready) ready(false, "server lost"); return true end, "server lost" },
	}
	for _, case in ipairs(refusals) do
		helpers.it("forces the fatal exit when it " .. case[1], function()
			World.run(nil, function(coordinator, world)
				world.on.teardown = case[2]
				coordinator.request_exit("quit")
				world.lease(true)
				world.take()
				world.input()
				helpers.assert_eq(world.take(), { "exit:input_drained", "exit:teardown_attempt", "teardown(exit)",
					"exit:teardown_failed", FATAL[1], FATAL[2] })
			end)
		end)

		helpers.it("reloads natively a marked reload when it " .. case[1], function()
			World.run(nil, function(coordinator, world)
				world.on.teardown = case[2]
				coordinator.request_reload("menu", "argument")
				world.lease(true)
				world.take()
				world.log = {}
				world.input()
				helpers.assert_eq(world.take(), { "reload:input_drained", "mark_reload(false)", "reload:reload_marked",
					"reload:teardown_attempt", "teardown(reload)", "reload:teardown_failed",
					"reload:reload_after_failed_teardown", "reload:hs_reload_called", "reload(argument)" })
				World.assert_log(world, "error Controlled reload could not complete its teardown (local teardown failed: ")
				helpers.assert_contains(world.log[1], case[3])
				helpers.assert_eq(world.timers[1].stops, 1)
				helpers.assert_eq(coordinator.is_pending(), false)
			end)
		end)
	end
end)

helpers.describe("termination failures: a pending teardown", function()
	helpers.it("waits for the exact callback, then runs what remains", function()
		World.run(nil, function(coordinator, world)
			world.on.teardown = function() return true, "pending" end
			coordinator.request_exit("quit")
			world.settle("lease")
			world.input()
			helpers.assert_eq(world.take(), { "exit:input_drained", "exit:teardown_attempt", "teardown(exit)", "exit:teardown_pending" })
			world.log = {}
			local first = world.ready
			helpers.assert_eq(first(true), true, "a second wait is still under way")
			helpers.assert_eq(world.take(), { "exit:teardown_attempt", "teardown(exit)", "exit:teardown_pending" })
			helpers.assert_eq(first(true), false)
			World.assert_log(world, "warn Duplicate local teardown readiness callback ignored.")
			helpers.assert_eq(world.take(), {})
			world.on.teardown = nil
			local second = world.ready
			helpers.assert_eq(second(true), true)
			helpers.assert_eq(world.take(), { "exit:teardown_attempt", "teardown(exit)", "exit:teardown_completed",
				"exit:log_drain_started", "begin_drain()" })
			world.log = {}
			helpers.assert_eq(second(true), false)
			helpers.assert_eq(world.log, {}, "nothing is logged into a draining sink")
			world.drained(true)
			world.take()
			helpers.assert_eq(second(true), false)
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("ends the process when the awaited owner did not settle, or the rest failed", function()
		for _, case in ipairs({
			{ function(world) world.ready(false, "server lost") end, 0 },
			{ function(world) world.ready("settled") end, 0 },
			{ function(world) world.on.teardown = function() return false end; world.ready(true) end, 1 },
		}) do
			World.run(nil, function(coordinator, world)
				world.on.teardown = function() return true, "pending" end
				coordinator.request_exit("quit")
				world.settle("input")
				case[1](world)
				local trace = world.take()
				helpers.assert_eq(counted(trace, "teardown(exit)"), case[2])
				helpers.assert_eq(tail(trace, 3), { "exit:teardown_failed", FATAL[1], FATAL[2] })
				helpers.assert_eq(coordinator.is_pending(), false)
			end)
		end
	end)
end)

helpers.describe("termination failures: a teardown settled out of turn", function()
	helpers.it("runs what remains when the callback settles inside the call, whatever the call answers", function()
		for _, answer in ipairs({ function() return true, "pending" end, function() return false end, function() error("late") end }) do
			World.run(nil, function(coordinator, world)
				world.on.teardown = function(_, ready)
					world.on.teardown = nil
					helpers.assert_eq(ready(true), true)
					return answer()
				end
				coordinator.request_exit("quit")
				local trace = world.settle("input")
				helpers.assert_eq(counted(trace, "teardown(exit)"), 2)
				helpers.assert_eq(tail(trace, 3), { "exit:teardown_completed", "exit:log_drain_started", "begin_drain()" })
			end)
		end
	end)

	helpers.it("keeps the first failure's teardown pending, then ends fatally without draining the log", function()
		World.run(nil, function(coordinator, world)
			world.on.drain_input = function() return false end
			world.on.teardown = function() return true, "pending" end
			coordinator.request_exit("quit")
			world.lease(true)
			helpers.assert_eq(coordinator.is_pending(), true)
			world.on.teardown = nil
			world.take()
			helpers.assert_eq(world.ready(true), false)
			helpers.assert_eq(world.take(), { "exit:teardown_attempt", "teardown(exit)", "exit:teardown_completed", FATAL[1], FATAL[2] })
		end)
	end)

	helpers.it("names both failures of a marked reload in the log", function()
		World.run(nil, function(coordinator, world)
			world.on.teardown = function() return true, "pending" end
			coordinator.request_reload("menu")
			world.lease(true)
			world.input()
			world.log = {}
			helpers.assert_eq(world.ready(false, "server lost"), false)
			World.assert_log(world, "(local teardown failed: server lost); reloading natively")
		end)
	end)
end)

helpers.describe("termination failures: log drain and last action", function()
	for _, case in ipairs({
		{ "refused", function() return false, "worker gone" end }, { "answered with something else", function() return "started" end },
		{ "raised", function() error("no worker") end },
	}) do
		helpers.it("exits fatally, silently, when the log drain is " .. case[1], function()
			World.run(nil, function(coordinator, world)
				world.on.begin_drain = case[2]
				coordinator.request_reload("menu")
				world.lease(true)
				world.take()
				world.log = {}
				world.input()
				helpers.assert_eq(tail(world.take(), 5), { "reload:log_drain_started", "begin_drain()", "reload:fatal_exit",
					"clear_reload()", "fatal_exit(70)" })
				helpers.assert_eq(world.log, {})
				helpers.assert_eq(world.timers[1].stops, 1)
			end)
		end)
	end

	helpers.it("exits fatally when the drain fails, or the finalizer refuses or raises", function()
		for _, case in ipairs({
			{ function(world) world.drained(false, "timeout") end, { "reload:log_drain_failed" } },
			{ function(world) world.drained("acknowledged") end, { "reload:log_drain_failed" } },
			{ function(world) world.on.finalize_teardown = function() return false end; world.drained(true) end,
				{ "reload:log_drained", "finalize_teardown()" } },
			{ function(world) world.on.finalize_teardown = function() error("timer stuck") end; world.drained(true) end,
				{ "reload:log_drained", "finalize_teardown()" } },
			{ function(world) world.on.finalize_teardown = function() return "done" end; world.drained(true) end,
				{ "reload:log_drained", "finalize_teardown()" } },
		}) do
			World.run(nil, function(coordinator, world)
				coordinator.request_reload("menu")
				world.settle("input")
				world.on.clear_reload = function() error("store closed") end
				world.log = {}
				case[1](world)
				local expected = case[2]
				for _, entry in ipairs({ "reload:fatal_exit", "clear_reload()", "fatal_exit(70)" }) do expected[#expected + 1] = entry end
				helpers.assert_eq(world.take(), expected)
				helpers.assert_eq(world.log, {})
				helpers.assert_eq(coordinator.is_pending(), false)
			end)
		end
	end)

	helpers.it("clears the mark and exits fatally when the last reload raises", function()
		World.run(nil, function(coordinator, world)
			world.on.reload = function() error("reload unavailable") end
			coordinator.request_reload("menu")
			local trace = world.settle()
			helpers.assert_eq(tail(trace, 6), { "reload:hs_reload_called", "reload()", "reload:hs_reload_raised",
				"reload:fatal_exit", "clear_reload()", "fatal_exit(70)" })
			helpers.assert_eq(world.timers[1].stops, 1)
		end)
	end)
end)

helpers.describe("termination failures: an exit over a reload", function()
	helpers.it("turns the pending reload into the exit, and joins without starting another", function()
		World.run(nil, function(coordinator, world)
			coordinator.request_reload("menu", "argument")
			world.take()
			helpers.assert_eq(coordinator.request_reload("again"), true)
			helpers.assert_eq(coordinator.request_reload_owned("reset", function() end), false)
			helpers.assert_eq(coordinator.pending_reason(), "menu")
			helpers.assert_eq(world.take(), {})
			world.log = {}
			helpers.assert_eq(coordinator.request_exit("quit", 9), true)
			World.assert_log(world, "info Pending controlled reload upgraded to an exit request.")
			helpers.assert_eq({ coordinator.pending_kind(), coordinator.pending_reason() }, { "exit", "quit" })
			helpers.assert_eq(world.take(), { "exit:upgraded_to_exit" })
			helpers.assert_eq(world.timers[1].stops, 1)
			helpers.assert_eq(coordinator.request_exit("later", 4), true)
			helpers.assert_eq(coordinator.request_reload("late"), true, "a reload joins the exit under way")
			helpers.assert_eq(coordinator.pending_reason(), "quit")
			local trace = world.settle()
			helpers.assert_eq(counted(trace, "exit(9)"), 1)
			helpers.assert_eq(counted(trace, "mark_reload(false)"), 0)
			helpers.assert_eq(world.timers[1].stops, 1, "the disarmed deadline is not stopped again")
		end)
	end)

	helpers.it("clears a committed mark and runs the exit-only teardown while the log drains", function()
		World.run(nil, function(coordinator, world)
			coordinator.request_reload("menu")
			world.settle("input")
			helpers.assert_eq(coordinator.request_exit("quit", 9), true)
			helpers.assert_eq(world.take(), { "clear_reload()", "exit:upgraded_to_exit", "teardown(exit)" })
			world.drained(true)
			helpers.assert_eq(world.take(), { "exit:log_drained", "finalize_teardown()", "exit:finalized", "exit(9)", FATAL[1], FATAL[2] })
		end)
	end)

	helpers.it("exits fatally when the mark cannot be cleared or the exit-only teardown fails", function()
		for _, case in ipairs({
			{ "clear_reload", function() return false end, { "clear_reload()", "reload:fatal_exit", "clear_reload()", "fatal_exit(70)" } },
			{ "clear_reload", function() error("store closed") end, { "clear_reload()", "reload:fatal_exit", "clear_reload()", "fatal_exit(70)" } },
			{ "teardown", function() return false end, { "clear_reload()", "exit:upgraded_to_exit", "teardown(exit)", FATAL[1], FATAL[2] } },
			{ "teardown", function() error("owner stuck") end, { "clear_reload()", "exit:upgraded_to_exit", "teardown(exit)", FATAL[1], FATAL[2] } },
		}) do
			World.run(nil, function(coordinator, world)
				coordinator.request_reload("menu")
				world.settle("input")
				world.on[case[1]] = case[2]
				helpers.assert_eq(coordinator.request_exit("quit"), false)
				helpers.assert_eq(world.take(), case[3])
				helpers.assert_eq(coordinator.is_pending(), false)
			end)
		end
	end)
end)

helpers.describe("termination failures: an exit over a reload that must compensate", function()
	helpers.it("aborts instead when the mark cannot be cleared before the teardown completed", function()
		World.run(nil, function(coordinator, world)
			world.on.teardown = function() return true, "pending" end
			coordinator.request_reload("menu")
			world.settle("input")
			world.on.clear_reload = function() return false end
			world.log = {}
			helpers.assert_eq(coordinator.request_exit("quit"), false)
			helpers.assert_eq(world.take(), { "clear_reload()", "reload:aborted", "clear_reload()" })
			World.assert_log(world, "reload-to-exit upgrade could not clear reload sentinel")
		end)
	end)

	helpers.it("takes the exit's abort callback only when the transition has none", function()
		for _, owned in ipairs({ true, false }) do
			World.run(nil, function(coordinator, world)
				local calls = {}
				local function record(name) return function() calls[#calls + 1] = name end end
				if owned then coordinator.request_reload_owned("reset", record("reload"))
				else coordinator.request_reload("menu") end
				coordinator.request_exit("quit", 0, record("exit"))
				coordinator.request_exit("again", 0, record("later"))
				world.lease(false)
				helpers.assert_eq(calls, { owned and "reload" or "exit" })
			end)
		end
	end)
end)

helpers.describe("termination failures: the user's quit", function()
	helpers.it("arms its deadline first, exits with 0 and forces the fatal status", function()
		World.run(nil, function(coordinator, world)
			helpers.assert_eq(coordinator.request_user_exit("menu_quit"), true)
			helpers.assert_eq(world.take(), { "schedule(12)", "exit:accepted", "exit:lease_fence_requested", "request_lease(menu_quit)" })
			World.assert_log(world, "info User exit 'menu_quit' requested; hard deadline 12.0 s.", "Controlled exit requested (reason: menu_quit)")
			world.settle("lease")
			world.log = {}
			world.timers[1].run()
			helpers.assert_eq(world.take(), { "fatal_exit(70)" })
			World.assert_log(world, "deadline-expired (pending stage: synthetic-input-drain)")
		end)
		World.run(nil, function(coordinator, world)
			coordinator.request_user_exit("menu_quit")
			helpers.assert_eq(counted(world.settle(), "exit(0)"), 1)
		end)
	end)

	helpers.it("forces the exit when the fence is refused", function()
		World.run(nil, function(coordinator, world)
			coordinator.request_user_exit("menu_quit")
			world.take()
			world.lease(false, "guardian lost")
			helpers.assert_eq(world.take(), { "exit:lease_fence_refused", "exit:aborted", "fatal_exit(70)" })
		end)
	end)

	helpers.it("tells a waiting release swap why, and logs a report that fails", function()
		local reasons = {}
		World.run({ report = function(reason) reasons[#reasons + 1] = reason; error("swap gone") end }, function(coordinator, world)
			helpers.assert_eq(coordinator.request_user_exit("menu_quit"), true)
			helpers.assert_eq(reasons, { "menu_quit" })
			World.assert_log(world, "User exit", "error The release swap could not be told of the user exit: ", "Controlled exit requested")
			helpers.assert_contains(world.log[2], "swap gone")
		end)
		World.run({ report = function() end }, function(coordinator, world)
			coordinator.request_user_exit("menu_quit")
			helpers.assert_eq(#world.log, 2, "a delivered report logs nothing")
		end)
	end)

	helpers.it("does not join a transition that took the driver under another admission", function()
		local tokens, coordinator_ref = {}, nil
		World.run({
			admission = function() tokens[#tokens + 1] = World.token(); return tokens[#tokens] end,
			report = function() coordinator_ref.request_reload("racing") end,
		}, function(coordinator, world)
			coordinator_ref = coordinator
			helpers.assert_eq(coordinator.request_user_exit("menu_quit"), false)
			helpers.assert_eq(#tokens, 2)
			helpers.assert_eq(coordinator.pending_kind(), "reload")
			helpers.assert_eq(tail(world.take(), 2), { "schedule(12)", "fatal_exit(70)" })
		end)
	end)
end)

return true
