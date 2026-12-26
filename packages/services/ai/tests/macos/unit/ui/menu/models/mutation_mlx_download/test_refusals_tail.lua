--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_refusals_tail.lua

--- ==============================================================================
--- MODULE: MLX Download Refusals
--- DESCRIPTION:
--- Refuses one step of the launch at a time (network policy, script files,
--- session, tasks, timers, PID record) and checks the reason the caller receives,
--- the notice, and that nothing started before stays behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local TIMER_REFUSED = world_support.refuse_timer
local NEW = "task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log"
local START = "task start tail | MLX download log tail"

--- Ends a clean launcher whose tail meets one refusal.
local function handover(hook, refusal, check)
	run({}, function(world)
		world.pull()
		world.task("launcher").emit("__DLPID__:4242\n", "")
		world.take()
		world.on[hook] = refusal
		check(world, world.task("launcher").finish(0, "", ""))
	end)
end





-- ===========================
-- ===========================
-- ======= 1/ Log Tail =======
-- ===========================
-- ===========================

helpers.describe("MLX download log tail refusals", function()
	helpers.it("ends the download without a tail", function()
		handover(NEW, "nil", function(world, result)
			eq(result, false)
			world.expect({
				"task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
				"icon reset",
				"cancelled tail_task_construction_failed",
				events.PROCESS_CLEANUP,
			})
		end)
	end)

	helpers.it("ends the download when the tail does not start", function()
		handover(START, "false", function(world, result)
			eq(result, false)
			world.expect({
				events.TAIL_STARTED,
				"task terminate tail",
				"task terminate tail",
				"icon reset",
				"cancelled tail_task_start_refused",
				events.PROCESS_CLEANUP,
			})
			eq(world.slots(), "download=free tail=tail", "an unproven stop keeps the slot")
		end)
		handover("running tail", function() return false end, function(world, result)
			eq(result, false)
			world.expect({
				events.TAIL_STARTED,
				"icon reset",
				"cancelled tail_task_start_refused",
				events.PROCESS_CLEANUP,
			})
			eq(world.slots(), "download=free tail=free")
		end)
		handover("running tail", "raise", function(world, result)
			eq(result, false)
			world.expect({
				events.TAIL_STARTED,
				"log error: Callback 'MLX download log tail post-start running-state probe' raised.",
				"log error: MLX download log tail post-start running-state probe was inconclusive: injected refusal at running tail.",
				"task terminate tail",
				"log error: Callback 'MLX download log tail running-state probe' raised.",
				"log error: MLX download log tail running-state probe was inconclusive: injected refusal at running tail.",
				"task terminate tail",
				"log error: Callback 'MLX download log tail running-state probe' raised.",
				"log error: MLX download log tail running-state probe was inconclusive: injected refusal at running tail.",
				"icon reset",
				"cancelled tail_task_start_refused",
				events.PROCESS_CLEANUP,
			})
		end)
	end)

	helpers.it("keeps what a tail sends while it is being started", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.take()
			world.on[START] = function()
				eq(world.task("tail").emit("one\n", ""), true)
				eq(world.task("tail").emit(nil, "two\n"), true)
				return true
			end
			eq(world.task("launcher").finish(0, "", ""), true)
			world.expect({
				events.TAIL_STARTED,
				"window update 0 | 0 | 1000000000 | one\n | nil",
				"window update 0 | 0 | 1000000000 | two\n | nil",
				events.MONITOR_ARMED,
			})
		end)
	end)
end)

helpers.describe("MLX download log tail refusals, part 2", function()
	helpers.it("waits for the exit file when the tail ends while it is being started", function()
		handover(START, function(...) return ... end, function(world) eq(world.armed(), "3 30") end)
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.take()
			world.on[START] = function()
				eq(world.task("tail").emit("one\n", ""), true)
				eq(world.task("tail").finish(1, "", ""), true)
				eq(world.task("tail").emit("two\n", ""), false)
				return true
			end
			eq(world.task("launcher").finish(0, "", ""), true)
			world.expect({
				events.TAIL_STARTED,
				"window update 0 | 0 | 1000000000 | one\n | nil",
				"timer arm 0.5",
				events.MONITOR_ARMED,
			})
			eq(world.slots(), "download=free tail=free")
		end)
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.take()
			world.on[START] = function()
				world.task("tail").finish(1, "", "")
				return false
			end
			eq(world.task("launcher").finish(0, "", ""), false)
			world.expect({
				events.TAIL_STARTED,
				"icon reset",
				"cancelled tail_task_start_refused",
				events.PROCESS_CLEANUP,
			})
			eq(world.slots(), "download=free tail=free")
		end)
	end)

	helpers.it("ends the download when the ended tail cannot arm its check", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.take()
			world.on["timer arm 0.5"] = TIMER_REFUSED
			world.on[START] = function()
				world.task("tail").finish(1, "", "")
				return true
			end
			eq(world.task("launcher").finish(0, "", ""), false)
			world.expect({
				events.TAIL_STARTED,
				"timer arm 0.5",
				"log error: MLX download 'tail_done' timer acquisition was refused.",
				"icon reset",
				"cancelled tail_completion_timer_refused",
				events.PROCESS_CLEANUP,
			})
		end)
	end)
end)

helpers.describe("MLX download log tail refusals, part 3", function()
	helpers.it("ends the download when its poll or stall timer cannot be armed", function()
		handover("timer arm 3", TIMER_REFUSED, function(world, result)
			eq(result, false)
			world.expect({
				events.TAIL_STARTED,
				"timer arm 3",
				"log error: MLX download 'poll' timer acquisition was refused.",
				"task terminate tail",
				"icon reset",
				"cancelled poll_timer_refused",
				events.PROCESS_CLEANUP,
			})
		end)
		handover("timer arm 30", TIMER_REFUSED, function(world, result)
			eq(result, false)
			world.expect({
				events.TAIL_STARTED,
				events.MONITOR_ARMED,
				"log error: MLX download 'timeout' timer acquisition was refused.",
				"timer cancel 3",
				"task terminate tail",
				"icon reset",
				"cancelled timeout_timer_refused",
				events.PROCESS_CLEANUP,
			})
		end)
	end)

	helpers.it("ignores the output of a tail that ended or was replaced", function()
		run({}, function(world)
			world.downloading()
			local tail = world.task("tail")
			tail.finish(0, "", "")
			world.take()
			eq(tail.emit("__BYTES__:900000000\n", ""), false)
			eq(tail.finish(0, "", ""), false)
			world.expect({})
		end)
	end)
end)
