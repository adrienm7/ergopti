--- tests/unit/ai/ui/menu/models/mutation_mlx_download/reattached/test_pause.lua

--- ==============================================================================
--- MODULE: MLX Reattached Download Pause
--- DESCRIPTION:
--- Parks a reattached monitor and resumes it: the detached process keeps running,
--- due timers and an ended tail wait, and nothing reaches the user in between. A
--- resume that is refused, superseded or paused again leaves the monitor parked.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local START_TAIL = "task start tail | MLX reattached download log tail"
local TIMER_REFUSED = world_support.refuse_timer
local tail_stops = world_support.stops

--- Pauses the monitor inside one event, and records what the pause answered.
--- @param world table
--- @param event string Hook key.
--- @return table seen { settled = boolean|nil }
local function pause_inside(world, event)
	local seen = {}
	world.once(event, function(...)
		seen.settled = world.obj.pause_reattached_download()
		return ...
	end)
	return seen
end

--- Parks a monitor whose poll came due, then resumes it with options.
local function resumed(options, check)
	run({}, function(world)
		world.reattached()
		world.obj.pause_reattached_download()
		world.fire(3)
		world.take()
		check(world, world.obj.resume_reattached_download(options and options(world)))
	end)
end





-- ==================================
-- ==================================
-- ======= 1/ Park and Resume =======
-- ==================================
-- ==================================

helpers.describe("MLX reattached download pause", function()
	helpers.it("answers for a manager that has nothing to park", function()
		run({}, function(world)
			eq(world.obj.pause_reattached_download(), true)
			eq(world.obj.resume_reattached_download(), true)
			world.pull()
			world.take()
			eq(world.obj.pause_reattached_download(), true)
			eq(world.obj.resume_reattached_download(), true)
			world.expect({}, "a launched download is not a reattached one")
			eq(world.task("launcher").emit("still running\n", ""), true)
		end)
	end)

	helpers.it("parks the due poll and arms it again on resume", function()
		run({}, function(world)
			world.reattached()
			eq(world.obj.pause_reattached_download(), true)
			eq(world.fire(3), true)
			eq(world.task("tail").emit("__BYTES__:500000000\n", ""), true)
			world.expect({}, "a parked monitor shows nothing")
			eq(world.armed(), "")
			eq(world.obj.resume_reattached_download(), true)
			world.expect({ "timer arm 3" })
			eq(world.fire(3), true)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer arm 3",
			})
			eq(world.obj.resume_reattached_download(), true)
			world.expect({}, "nothing is parked twice")
		end)
	end)

	helpers.it("parks the check of a tail that already ended", function()
		run({}, function(world)
			world.reattached()
			world.task("tail").finish(0, "", "")
			world.obj.pause_reattached_download()
			eq(world.fire(0.5), true)
			world.take()
			world.files[EXIT] = "0"
			eq(world.obj.resume_reattached_download(), true)
			world.expect({ "timer arm 0.5" })
			eq(world.fire(0.5), true)
			eq(world.obj.has_reattached_download(), false)
		end)
	end)

	helpers.it("finishes after resume a tail that ended while parked", function()
		run({}, function(world)
			world.reattached()
			world.obj.pause_reattached_download()
			eq(world.task("tail").finish(0, "", ""), true)
			world.expect({})
			eq(world.slots(), "download=free tail=reattached")
			world.files[EXIT] = "0"
			eq(world.obj.resume_reattached_download(), true)
			world.expect({ "timer arm 0" }, "the end waits for the committed resume")
			eq(world.fire(0), true)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer cancel 3",
				events.REATTACHED_CLEANED,
				"icon reset",
				events.INSTALLED_NOTICE,
				"terminal true",
				"log info: Reattach: download finished (exit=0).",
			})
			eq(world.obj.has_reattached_download(), false)
		end)
	end)
end)

helpers.describe("MLX reattached download pause, part 2", function()
	helpers.it("lets the poll go on when the parked tail ended before the process", function()
		run({}, function(world)
			world.reattached()
			world.obj.pause_reattached_download()
			world.task("tail").finish(0, "", "")
			world.obj.resume_reattached_download()
			world.take()
			eq(world.fire(0), true)
			world.expect({ "open /tmp/hs_mlx_dl_4321.log.exit r" })
			eq(world.armed(), "3")
			eq(world.obj.resume_reattached_download(), true)
			world.expect({}, "the ended tail is settled")
		end)
		run({}, function(world)
			world.reattached()
			world.obj.pause_reattached_download()
			world.fire(3)
			world.task("tail").finish(0, "", "")
			eq(world.obj.resume_reattached_download(), true)
			world.expect({ "timer arm 3", "timer arm 0" })
		end)
	end)

	helpers.it("waits for the globally committed state before it ends the download", function()
		run({}, function(world)
			world.reattached()
			world.obj.pause_reattached_download()
			world.task("tail").finish(0, "", "")
			world.files[EXIT] = "0"
			local committed = false
			eq(world.obj.resume_reattached_download({
				is_current = function() return committed end,
				resume_is_current = function() return true end,
			}), true)
			world.take()
			eq(world.fire(0), true)
			world.expect({ "timer arm 0.05" })
			world.on["timer arm 0.05"] = TIMER_REFUSED
			eq(world.fire(0.05), false)
			world.on["timer arm 0.05"] = nil
			committed = true
			eq(world.obj.resume_reattached_download(), true)
			eq(world.fire(0), true)
			eq(world.obj.has_reattached_download(), false)
		end)
	end)

	helpers.it("treats a raising committed state as not committed", function()
		run({}, function(world)
			world.reattached()
			world.obj.pause_reattached_download()
			world.task("tail").finish(0, "", "")
			local calls = 0
			world.obj.resume_reattached_download({ is_current = function()
				calls = calls + 1
				if calls > 1 then error("no state", 0) end
				return true
			end })
			world.take()
			eq(world.fire(0), true)
			world.expect({
				"log error: Callback 'MLX reattached resume-commit freshness check' raised.",
				"timer arm 0.05",
			})
		end)
	end)
end)

helpers.describe("MLX reattached download pause, part 3", function()
	helpers.it("arms one end for two resumes", function()
		run({}, function(world)
			world.reattached()
			world.obj.pause_reattached_download()
			world.task("tail").finish(0, "", "")
			world.obj.resume_reattached_download()
			eq(world.armed(), "0 3")
			world.obj.pause_reattached_download()
			world.take()
			eq(world.obj.resume_reattached_download(), true)
			world.expect({})
			world.obj.pause_reattached_download()
			world.fire(0)
			eq(world.obj.resume_reattached_download(), true)
			world.expect({ "timer arm 0" }, "a parked end is armed once")
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Refused Resume =======
-- =================================
-- =================================

helpers.describe("MLX reattached download refused resume", function()
	helpers.it("asks the resume's own freshness, else the monitor's", function()
		resumed(nil, function(world, result)
			eq(result, true)
			world.expect({ "timer arm 3" })
		end)
		resumed(function(world)
			world.current = false
			return nil
		end, function(world, result)
			eq(result, false)
			world.expect({})
			world.current = true
			eq(world.obj.resume_reattached_download(), true, "a refused resume can be retried")
		end)
		resumed(function(world)
			world.current = false
			return { resume_is_current = function() return true end }
		end, function(_, result) eq(result, true) end)
		resumed(function() return { is_current = function() return false end } end,
			function(_, result) eq(result, false, "a new freshness check answers for the resume too") end)
		resumed(function(world)
			world.current = false
			return { is_current = function() return true end, resume_is_current = "yes" }
		end, function(_, result) eq(result, true) end)
		resumed(function() return { resume_is_current = function() error("no", 0) end } end, function(world, result)
			eq(result, false)
			world.expect({ "log error: Callback 'MLX reattached local-resume freshness check' raised." })
		end)
		resumed(function() return { resume_is_current = function() return 1 end } end,
			function(_, result) eq(result, false, "only an exact true is current") end)
		resumed(function() return { is_current = 7, on_terminal = 7 } end,
			function(_, result) eq(result, true) end)
	end)

	helpers.it("reports the end to the observer of the resume", function()
		for _, replaced in ipairs({ true, false }) do
			resumed(function(world)
				return { on_terminal = replaced and function(success)
					world.event("resumed terminal " .. tostring(success))
				end or nil }
			end, function(world)
				world.files[EXIT] = "0"
				tail_stops(world)
				world.fire(3)
				helpers.assert_contains(table.concat(world.take(), "\n"),
					(replaced and "\nresumed terminal true\n" or "\nterminal true\n"))
			end)
		end
	end)
end)

helpers.describe("MLX reattached download refused resume, part 2", function()
	helpers.it("stays parked when a timer cannot be armed again", function()
		resumed(function(world)
			world.on["timer arm 3"] = TIMER_REFUSED
			return nil
		end, function(world, result)
			eq(result, false)
			world.expect({
				"timer arm 3",
				"log error: MLX download 'poll' timer acquisition was refused.",
			})
			eq(world.task("tail").emit("x\n", ""), true)
			world.expect({}, "the monitor is still parked")
			world.on["timer arm 3"] = nil
			eq(world.obj.resume_reattached_download(), true)
			eq(world.armed(), "3")
		end)
		run({}, function(world)
			world.reattached()
			world.obj.pause_reattached_download()
			world.task("tail").finish(0, "", "")
			world.on["timer arm 0"] = TIMER_REFUSED
			eq(world.obj.resume_reattached_download(), false)
			world.on["timer arm 0"] = nil
			eq(world.fire(3), true)
			eq(world.armed(), "", "the monitor is parked again")
			eq(world.obj.resume_reattached_download(), true)
			eq(world.armed(), "0 3")
		end)
	end)

	helpers.it("stays parked when a pause arrives during the resume", function()
		run({}, function(world)
			world.reattached()
			world.obj.pause_reattached_download()
			world.fire(3)
			local settled
			eq(world.obj.resume_reattached_download({ resume_is_current = function()
				settled = world.obj.pause_reattached_download()
				return true
			end }), false)
			eq(settled, false, "the freshness check is still on the stack")
			world.expect({}, "a superseded resume arms nothing")
			local seen = pause_inside(world, "timer arm 3")
			eq(world.obj.resume_reattached_download(), false)
			eq(seen.settled, false, "a timer is being armed")
			eq(world.armed(), "")
			eq(world.obj.resume_reattached_download(), true)
			eq(world.armed(), "3")
		end)
	end)
end)

helpers.describe("MLX reattached download refused resume, part 3", function()
	helpers.it("refuses to resume from inside its own callbacks", function()
		run({}, function(world)
			world.reattached()
			local inside
			world.once("window update 0 | 0 | 1000000000 | x\n | nil", function()
				inside = world.obj.resume_reattached_download()
			end)
			world.task("tail").emit("x\n", "")
			eq(inside, false)
			world.once("timer arm 3", function(...)
				inside = world.obj.resume_reattached_download()
				return ...
			end)
			inside = nil
			world.fire(3)
			eq(inside, false)
			eq(world.obj.resume_reattached_download(), true)
		end)
		run({}, function(world)
			local inside
			world.once(START_TAIL, function(...)
				inside = world.obj.resume_reattached_download()
				return ...
			end)
			world.reattach()
			eq(inside, false)
		end)
	end)

	helpers.it("refuses to resume a cancelled monitor", function()
		run({}, function(world)
			world.reattached()
			world.window.on_cancel()
			world.obj.pause_reattached_download()
			eq(world.obj.resume_reattached_download(), false)
			eq(world.fire(0.25), true, "the cleanup runs under a pause")
		end)
	end)
end)
