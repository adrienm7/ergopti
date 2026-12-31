--- tests/unit/core/lifecycle/engine/shutdown/test_termination_transitions.lua

--- ==============================================================================
--- MODULE: Controlled Termination Transitions
--- DESCRIPTION:
--- Follows one reload and one exit through every stage, asserting the complete
--- ordered trace of breadcrumbs and native calls, the stage each wait is named by,
--- and what the reload deadline does at each of them.
---
--- FEATURES & RATIONALE:
--- 1. A step out of order is the defect this module exists to prevent: the trace
---    is compared whole, so an added, lost or moved step fails.
--- 2. The breadcrumb names are read from user reports after a lost reload.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.lifecycle.termination_world")

local ACCEPTED = { "reload:accepted", "schedule(30)", "reload:lease_fence_requested", "request_lease(menu)" }
local FENCED = { "reload:lease_fenced", "reload:input_drain_started", "drain_input()" }
local TORN_DOWN = { "reload:input_drained", "mark_reload(false)", "reload:reload_marked", "reload:teardown_attempt",
	"teardown(reload)", "reload:teardown_completed", "reload:log_drain_started", "begin_drain()" }

helpers.describe("termination transitions: reload", function()
	helpers.it("fences, drains, tears down, drains the log and reloads, naming each wait", function()
		World.run(nil, function(coordinator, world)
			local function owner()
				return { coordinator.pending_kind() or "none", coordinator.pending_reason() or "none",
					coordinator.pending_stage(), coordinator.is_pending(), coordinator.terminal_in_progress() }
			end
			helpers.assert_eq(owner(), { "none", "none", "none", false, false })
			helpers.assert_eq(coordinator.request_reload("menu", "argument", nil, 3), true)
			helpers.assert_eq(world.take(), ACCEPTED)
			helpers.assert_eq(owner(), { "reload", "menu", "karabiner-lease-fence", true, true })
			world.lease(true, "stopped")
			helpers.assert_eq(world.take(), FENCED)
			helpers.assert_eq(owner(), { "reload", "menu", "synthetic-input-drain", true, true })
			world.input()
			helpers.assert_eq(world.take(), TORN_DOWN)
			helpers.assert_eq(owner(), { "reload", "menu", "logger-drain", true, true })
			World.assert_log(world, "info Controlled reload requested (reason: menu).",
				"info Exact Karabiner lease fenced; completing controlled reload.")
			local arguments
			world.on.reload = function(...) arguments = table.pack(...) end
			world.drained(true)
			helpers.assert_eq(arguments, { n = 3, "argument", nil, 3 })
			helpers.assert_eq(world.take(), { "reload:log_drained", "finalize_teardown()", "reload:finalized",
				"reload:hs_reload_called", "reload(argument, nil, 3)", "reload:hs_reload_returned" })
			helpers.assert_eq(owner(), { "none", "none", "none", false, false })
			helpers.assert_eq(world.timers[1].stops, 1, "a settled reload disarms its deadline")
			helpers.assert_eq(#world.log, 2, "nothing is logged once the log is drained")
		end)
	end)

	helpers.it("hands the mark the pause of the request, not the one its own fence leaves (reload-pause)", function()
		for label, case in pairs({
			paused = { function() return true end, true }, awake = { function() return false end, false },
			unreadable = { function() error("lost") end, false }, unknown = { function() return nil end, false },
		}) do
			World.run({ capture_pause = case[1] }, function(coordinator, world)
				coordinator.request_reload("menu")
				world.lease(true)
				world.input()
				local marked = {}
				for _, step in ipairs(world.take()) do
					if step:find("^mark_reload") then marked[#marked + 1] = step end
				end
				helpers.assert_eq(marked, { "mark_reload(" .. tostring(case[2]) .. ")" }, label)
				helpers.assert_eq(#world.log > 2, label == "unreadable" or label == "unknown", label .. ": a lost state is logged")
			end)
		end
	end)

	helpers.it("ignores every callback that settles twice, and warns only while the log is live", function()
		World.run(nil, function(coordinator, world)
			coordinator.request_reload("menu")
			local lease = world.lease
			lease(true)
			world.log = {}
			lease(false, "late refusal")
			World.assert_log(world, "warn Duplicate controlled reload lease callback ignored.")
			local input, drained = world.input, nil
			input()
			drained = world.drained
			world.take()
			input()
			helpers.assert_eq(world.take(), {})
			drained(true)
			world.take()
			drained(false)
			lease(true)
			input()
			helpers.assert_eq(world.take(), {})
			helpers.assert_eq(#world.log, 1, "a settled transition logs nothing")
		end)
	end)
end)

helpers.describe("termination transitions: synchronous stages", function()
	helpers.it("completes when every stage settles inside its own request", function()
		World.run(nil, function(coordinator, world)
			world.on.request_lease = function(_, settle) settle(true); return true end
			world.on.drain_input = function(settle) settle(); return true end
			world.on.begin_drain = function(settle) settle(true); return true end
			helpers.assert_eq(coordinator.request_reload("menu"), true)
			helpers.assert_eq(coordinator.is_pending(), false)
			helpers.assert_eq(world.trace[#world.trace], "reload:hs_reload_returned")
		end)
	end)

	helpers.it("lets a synchronous completion outrank what its request answers afterwards", function()
		for _, answer in ipairs({ function() return false end, function() error("late failure") end }) do
			for _, stage in ipairs({ "request_lease", "drain_input", "begin_drain" }) do
				World.run(nil, function(coordinator, world)
					world.on.request_lease = function(_, settle) settle(true); return true end
					world.on.drain_input = function(settle) settle(); return true end
					world.on.begin_drain = function(settle) settle(true); return true end
					local healthy = world.on[stage]
					world.on[stage] = function(...) healthy(...); return answer() end
					helpers.assert_eq(coordinator.request_reload("menu"), true, stage)
					helpers.assert_eq(world.trace[#world.trace], "reload:hs_reload_returned", stage)
				end)
			end
		end
	end)

	helpers.it("runs without a breadcrumb, and despite one that raises", function()
		for _, break_it in ipairs({
			function(world) world.deps.record_stage = nil end,
			function(world) world.on.record_stage = function() error("disk full") end end,
		}) do
			World.run({ init = false }, function(coordinator, world)
				break_it(world)
				helpers.assert_eq(coordinator.init(world.deps), true)
				helpers.assert_eq(coordinator.request_reload("menu"), true)
				world.settle()
				helpers.assert_eq(coordinator.is_pending(), false)
			end)
		end
	end)
end)

helpers.describe("termination transitions: exit", function()
	helpers.it("exits with the requested status through the same stages", function()
		World.run(nil, function(coordinator, world)
			helpers.assert_eq(coordinator.request_exit("quit", 17), true)
			helpers.assert_eq(coordinator.pending_kind(), "exit")
			helpers.assert_eq(world.take(), { "exit:accepted", "exit:lease_fence_requested", "request_lease(quit)" })
			helpers.assert_eq(world.settle("input"), { "exit:lease_fenced", "exit:input_drain_started", "drain_input()",
				"exit:input_drained", "exit:teardown_attempt", "teardown(exit)", "exit:teardown_completed",
				"exit:log_drain_started", "begin_drain()" })
			-- os.exit never returns: a native exit that does is a failed one.
			world.drained(true)
			helpers.assert_eq(world.take(), { "exit:log_drained", "finalize_teardown()", "exit:finalized", "exit(17)",
				"exit:fatal_exit", "fatal_exit(70)" })
			helpers.assert_eq(coordinator.is_pending(), false)
			World.assert_log(world, "Controlled exit requested (reason: quit).", "completing controlled exit.")
		end)
	end)

	for _, case in ipairs({
		{ "0 by default", nil, "exit(0)" }, { "0", 0, "exit(0)" }, { "255", 255, "exit(255)" },
	}) do
		helpers.it("accepts the status " .. case[1], function()
			World.run(nil, function(coordinator, world)
				helpers.assert_eq(coordinator.request_exit("quit", case[2]), true)
				helpers.assert_eq(world.settle()[16], case[3])
			end)
		end)
	end

	helpers.it("goes on when the request itself cannot be logged", function()
		World.run(nil, function(coordinator, world)
			world.on.log = function() error("sink closed") end
			helpers.assert_eq(coordinator.request_exit("quit"), true)
			helpers.assert_eq(world.take()[3], "request_lease(quit)")
		end)
	end)

	helpers.it("forces the fatal status once when the exit raises", function()
		World.run(nil, function(coordinator, world)
			world.on.exit = function() error("exit unavailable") end
			world.on.fatal_exit = function() error("exit unavailable") end
			coordinator.request_exit("quit", 3)
			local trace = world.settle()
			helpers.assert_eq({ trace[#trace - 2], trace[#trace - 1], trace[#trace] },
				{ "exit(3)", "exit:fatal_exit", "fatal_exit(70)" })
			helpers.assert_eq(coordinator.is_pending(), false)
		end)
	end)
end)

helpers.describe("termination transitions: the reload deadline", function()
	local NATIVE = "reload(argument)"
	for _, case in ipairs({
		{ "the lease fence", nil, "karabiner-lease-fence", true },
		{ "the input drain", "lease", "synthetic-input-drain", true },
	}) do
		helpers.it("reloads natively while waiting on " .. case[1], function()
			World.run(nil, function(coordinator, world)
				coordinator.request_reload("menu", "argument")
				if case[2] then world.settle(case[2]) end
				world.take()
				world.log = {}
				world.timers[1].run()
				helpers.assert_eq(world.take(), { "reload:reload_deadline", "mark_reload(false)", "reload:hs_reload_called", NATIVE })
				World.assert_log(world, "error Controlled reload did not settle within 30.0 s (waiting on " .. case[3] .. ")")
				helpers.assert_eq(world.timers[1].stops, 0, "a deadline being delivered is not stopped")
				helpers.assert_eq(coordinator.is_pending(), false)
				world.timers[1].run()
				world.lease(true)
				if world.input then world.input() end
				helpers.assert_eq(world.take(), {}, "the replaced reload is inert")
			end)
		end)
	end
end)

helpers.describe("termination transitions: the reload deadline after the fence", function()
	helpers.it("names a teardown that waits, and does not mark the reload twice", function()
		World.run(nil, function(coordinator, world)
			world.on.teardown = function() return true, "pending" end
			coordinator.request_reload("menu")
			world.settle("input")
			helpers.assert_eq(coordinator.pending_stage(), "local-teardown (awaiting MLX server completion)")
			world.log = {}
			world.timers[1].run()
			helpers.assert_eq(world.take(), { "reload:reload_deadline", "reload:hs_reload_called", "reload()" })
			World.assert_log(world, "(waiting on local-teardown (awaiting MLX server completion))")
			helpers.assert_eq(world.ready(true), false)
			helpers.assert_eq(world.take(), {})
		end)
	end)

	helpers.it("logs nothing once the log drain has started", function()
		World.run(nil, function(coordinator, world)
			coordinator.request_reload("menu")
			world.settle("input")
			world.log = {}
			world.timers[1].run()
			helpers.assert_eq(world.take(), { "reload:reload_deadline", "reload:hs_reload_called", "reload()" })
			world.drained(true)
			helpers.assert_eq(world.take(), {}, "the late drain belongs to no transition")
			helpers.assert_eq(world.log, {})
		end)
	end)

	for _, mark in ipairs({ function() return false end, function() error("store closed") end }) do
		helpers.it("reloads even when its mark is refused or raises", function()
			World.run(nil, function(coordinator, world)
				world.on.mark_reload = mark
				coordinator.request_reload("menu")
				world.take()
				world.timers[1].run()
				helpers.assert_eq(world.take(), { "reload:reload_deadline", "mark_reload(false)", "reload:hs_reload_called", "reload()" })
			end)
		end)
	end

	helpers.it("exits with the fatal status when the native reload raises", function()
		World.run(nil, function(coordinator, world)
			world.on.reload = function() error("reload unavailable") end
			world.on.fatal_exit = function() error("exit unavailable") end
			coordinator.request_reload("menu")
			world.take()
			world.timers[1].run()
			helpers.assert_eq(world.take(), { "reload:reload_deadline", "mark_reload(false)", "reload:hs_reload_called",
				"reload()", "reload:hs_reload_raised", "fatal_exit(70)" })
		end)
	end)
end)

helpers.describe("termination transitions: a deadline that is late, early or missing", function()
	helpers.it("does not touch an exit, a later reload or a settled one", function()
		World.run(nil, function(coordinator, world)
			coordinator.request_reload("menu")
			coordinator.request_exit("quit")
			helpers.assert_eq(world.timers[1].stops, 1, "an exit has no reload deadline")
			world.take()
			world.timers[1].run()
			helpers.assert_eq(world.take(), {})
			helpers.assert_eq(coordinator.pending_kind(), "exit")
		end)
		World.run(nil, function(coordinator, world)
			coordinator.request_reload("first")
			world.settle()
			coordinator.request_reload("second")
			world.take()
			world.timers[1].run()
			helpers.assert_eq(world.take(), {})
			helpers.assert_eq(coordinator.pending_reason(), "second")
		end)
	end)

	helpers.it("is reported when delivered inline, by whether the native reload ran", function()
		for _, case in ipairs({ { nil, true }, { function() error("reload unavailable") end, false } }) do
			World.run(nil, function(coordinator, world)
				local stops = 0
				world.on.reload = case[1]
				world.on.schedule = function(_, run)
					run()
					return { stop = function(self) stops = stops + 1; return self end }
				end
				helpers.assert_eq(coordinator.request_reload("menu"), case[2])
				helpers.assert_eq(world.lease, nil, "a replaced reload requests no lease")
				helpers.assert_eq(stops, 1, "the timer returned afterwards is retired")
				helpers.assert_eq(coordinator.is_pending(), false)
			end)
		end
		for _, handle in ipairs({ { nil }, { {} }, { "timer" } }) do
			World.run(nil, function(coordinator, world)
				world.on.schedule = function(_, run) run(); return handle[1] end
				helpers.assert_eq(coordinator.request_reload("menu"), true)
				helpers.assert_eq(coordinator.retry_deadline_cleanup(), true, "nothing was retained")
			end)
		end
	end)

	for _, case in ipairs({
		{ "raises", function() error("no run loop") end, "no run loop" },
		{ "raises an object that can stop", function() error({ stop = function() error("not the timer") end }) end, "error object (table)" },
		{ "returns nothing", function() return nil end, "armed: nil" },
		{ "returns false", function() return false end, "armed: false" },
		{ "returns a handle without stop", function() return {} end, "error object (table)" },
	}) do
		helpers.it("refuses the reload, before any fence, when the scheduler " .. case[1], function()
			World.run(nil, function(coordinator, world)
				local aborted = 0
				world.on.schedule = case[2]
				helpers.assert_eq(coordinator.request_reload_owned("menu", function() aborted = aborted + 1 end), false)
				helpers.assert_eq(world.take(), { "reload:accepted", "schedule(30)", "reload:aborted" })
				World.assert_log(world, "error Controlled reload deadline could not be armed: ",
					"error Controlled reload aborted: reload deadline unavailable.")
				helpers.assert_contains(world.log[1], case[3])
				helpers.assert_eq(aborted, 0, "a refused request compensates in its own caller")
				helpers.assert_eq(coordinator.is_pending(), false)
			end)
		end)
	end
end)

helpers.describe("termination transitions: a deadline timer that does not stop", function()
	--- A real userdata, as every hs.timer is, whose stop runs `stop`.
	local function userdata_timer(stop)
		-- Any closed file handle will do; this very file is always there to open.
		local object = assert(io.open(debug.getinfo(1, "S").source:sub(2), "rb"))
		object:close()
		return debug.setmetatable(object, { __index = { stop = stop } })
	end

	for _, case in ipairs({
		{ "a table answering true", function() return { stop = function() return true end } end, true },
		{ "a table answering nothing", function() return { stop = function() end } end, false },
		{ "a table answering false", function() return { stop = function() return false end } end, false },
		{ "a table that raises", function() return { stop = function() error("collected") end } end, false },
		{ "a table raising true", function() return { stop = function() error(true) end } end, false },
		{ "a userdata answering itself", function() return userdata_timer(function(self) return self end) end, true },
		{ "a userdata answering true", function() return userdata_timer(function() return true end) end, false },
	}) do
		helpers.it("counts as stopped " .. case[1] .. ": " .. tostring(case[3]), function()
			World.run(nil, function(coordinator, world)
				world.on.schedule = case[2]
				coordinator.request_reload("menu")
				world.settle()
				helpers.assert_eq(coordinator.retry_deadline_cleanup(), case[3])
				world.on.schedule = nil
				coordinator.request_reload("again")
				world.settle()
				coordinator.retry_deadline_cleanup()
				helpers.assert_eq(world.timers[1].stops, 1, "a stopped timer is not stopped again")
			end)
		end)
	end

	helpers.it("retries every retained timer, dropping only those that stop", function()
		World.run(nil, function(coordinator, world)
			world.on.stop = function() return false end
			for _, reason in ipairs({ "first", "second", "third" }) do
				coordinator.request_reload(reason)
				world.settle()
			end
			local function stops() return { world.timers[1].stops, world.timers[2].stops, world.timers[3].stops } end
			helpers.assert_eq(stops(), { 3, 2, 1 }, "each new request retries what is retained")
			local stuck = world.timers[2]
			world.on.stop = function(timer)
				helpers.assert_eq(coordinator.retry_deadline_cleanup(), false, "a retry in progress is not settled")
				return timer ~= stuck and timer
			end
			helpers.assert_eq(coordinator.retry_deadline_cleanup(), false)
			helpers.assert_eq(stops(), { 4, 3, 2 })
			world.on.stop = nil
			helpers.assert_eq(coordinator.retry_deadline_cleanup(), true)
			helpers.assert_eq(coordinator.retry_deadline_cleanup(), true)
			helpers.assert_eq(stops(), { 4, 4, 2 })
		end)
	end)
end)

return true
