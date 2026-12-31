--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_late_answers.lua

--- ==============================================================================
--- MODULE: MLX Download Late Answers
--- DESCRIPTION:
--- What a download answers to a task that reports after the end: a revoked
--- download refuses the report of its log tail, and a caller that left or a retry
--- pressed in the middle of a step stops that step.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local TAIL = events.TAIL_STARTED[1]

--- Acts at one freshness check, counted from now.
--- @param world table
--- @param position number
--- @param act function Its result, when it returns one, is the caller's answer.
local function at_check(world, position, act)
	local seen = 0
	world.on["is_current"] = function(...)
		seen = seen + 1
		if seen ~= position then return ... end
		local answer = act()
		if answer ~= nil then return answer end
		return ...
	end
end

--- Checks that the log tail of a finished download reports to nobody.
--- @param plan table World plan.
--- @param finish function Ends the download; receives the world.
--- @param reason string Reason the caller receives.
local function refuses_tail(plan, finish, reason)
	run(plan, function(world)
		world.downloading()
		finish(world)
		world_support.assert_ended(table.concat(world.take(), "\n"), reason)
		eq(world.task("tail").finish(15, "", ""), false, reason)
		eq(world.slots(), "download=free tail=free", reason)
	end)
end

--- Lets a successful process end be found by the poll.
--- @param world table
local function complete(world)
	world.files[world_support.EXIT] = "0"
	world.fire(3)
end





-- =====================================
-- =====================================
-- ======= 1/ Tail After The End =======
-- =====================================
-- =====================================

helpers.describe("MLX download log tail after the end", function()
	helpers.it("is refused once a waiting retry was canceled", function()
		refuses_tail({}, function(world)
			world.window.on_retry()
			world.window.on_cancel()
		end, "user_cancelled")
	end)

	helpers.it("is refused once the retry timer was refused", function()
		refuses_tail({}, function(world)
			world.on["timer arm 0.05"] = world_support.refuse_timer
			world.window.on_retry()
		end, "retry_timer_refused")
	end)

	helpers.it("is refused once the model cache could not be invalidated", function()
		refuses_tail({}, function(world)
			world.on["cache invalidated"] = "false"
			complete(world)
		end, "cache_invalidation_failed")
	end)

	helpers.it("is refused once the server failed", function()
		refuses_tail({}, function(world)
			complete(world)
			world.server.failure("no port")
		end, "no port")
	end)

	helpers.it("is refused once the server could not be asked", function()
		refuses_tail({ server = false }, complete, "server_start_refused")
	end)

	helpers.it("is refused once the caller left as the exit code was read", function()
		refuses_tail({}, function(world)
			world.once("remove " .. world_support.EXIT, function(...)
				world.current = false
				return ...
			end)
			complete(world)
		end, "stale")
	end)

	helpers.it("is refused when its construction was refused", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.on[TAIL] = "false"
			eq(world.task("launcher").finish(0, "", ""), false)
			eq(world.task("tail").finish(0, "", ""), false)
		end)
	end)

	helpers.it("is refused once another window took the place of the retried one", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.on["signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"] = world_support.exits(72)
			world.on[TAIL] = function()
				world.window.on_retry()
				return nil
			end
			world.task("launcher").finish(0, "", "")
			world.session = world.session + 1
			eq(world.fire(0.05), false)
			world_support.assert_ended(table.concat(world.take(), "\n"), "presentation_superseded")
			eq(world.task("tail").finish(0, "", ""), false)
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Interrupted Steps =======
-- ====================================
-- ====================================

helpers.describe("MLX download interrupted step", function()
	helpers.it("answers no download to a caller that left as the window opened", function()
		run({}, function(world)
			world.once(events.LAUNCHER_STARTED[1], function(...)
				world.current = false
				return ...
			end)
			eq(world.pull(), false)
		end)
	end)

	helpers.it("starts no log tail for a caller that left after the launcher", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			at_check(world, 3, function()
				world.current = false
				return false
			end)
			eq(world.task("launcher").finish(0, "", ""), false)
			world_support.assert_ended(table.concat(world.take(), "\n"), "stale")
		end)
	end)

	helpers.it("keeps the retry pressed just before the log tail starts", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			at_check(world, 2, function() world.window.on_retry() end)
			eq(world.task("launcher").finish(0, "", ""), false)
			eq(world.armed(), "0.05 0.25", "the retry waits for the process to end")
			world_support.assert_ended(table.concat(world.take(), "\n"), "")
		end)
	end)

	helpers.it("keeps the retry pressed as the launcher output is read", function()
		run({}, function(world)
			world.pull()
			at_check(world, 3, function() world.window.on_retry() end)
			eq(world.task("launcher").emit("__DLPID__:4242\n", ""), false)
			eq(world.armed(), "0.05 0.25", "the retry waits for the process to end")
			world_support.assert_ended(table.concat(world.take(), "\n"), "")
		end)
	end)
end)
