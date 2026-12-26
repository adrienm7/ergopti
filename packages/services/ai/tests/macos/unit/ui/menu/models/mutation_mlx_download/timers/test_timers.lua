--- tests/unit/ai/ui/menu/models/mutation_mlx_download/timers/test_timers.lua

--- ==============================================================================
--- MODULE: MLX Download Owned Timers
--- DESCRIPTION:
--- Refuses, delays or repeats the native stop and start of the timers a download
--- owns. A callback runs once, only after its timer is settled, and a timer that
--- cannot be stopped keeps the download slot.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local gone = world_support.exits(72)

--- Returns the latest scheduler handle of one delay.
--- @param world table
--- @param delay number
--- @return table handle
local function handle_of(world, delay)
	for index = #world.timers, 1, -1 do
		if world.timers[index].delay == delay then return world.timers[index] end
	end
	error("no timer of " .. delay)
end





-- ================================
-- ================================
-- ======= 1/ Refused Stops =======
-- ================================
-- ================================

helpers.describe("MLX download timer stop", function()
	helpers.it("runs a callback once its refused stop is settled", function()
		run({}, function(world)
			world.downloading()
			world.on["stop 3"] = "false"
			eq(world.fire(3), false)
			world.expect({ "timer observe 3" })
			eq(handle_of(world, 3).callback(), false)
			world.expect({}, "a repeated delivery attaches no second observer")
			world.settle(3)
			world.expect({ "open " .. EXIT .. " r", "timer arm 3" })
			world.on["stop 3"] = nil
		end)
	end)

	helpers.it("observes again when the first observation was refused", function()
		for _, refusal in ipairs({ "false", "nil", "raise" }) do
			run({}, function(world)
				world.downloading()
				world.on["stop 3"] = "false"
				world.on["timer observe 3"] = refusal
				eq(world.fire(3), false)
				world.on["timer observe 3"] = nil
				world.take()
				eq(handle_of(world, 3).callback(), false)
				world.expect({ "timer observe 3" })
			end)
		end
	end)

	helpers.it("ignores a delivery that arrives after the timer was canceled", function()
		run({}, function(world)
			world.downloading()
			local poll = handle_of(world, 3)
			world.window.on_cancel()
			world.take()
			eq(poll.callback(), false)
			world.expect({})
		end)
	end)

	helpers.it("keeps the slot while a timer cannot be stopped", function()
		for _, refusal in ipairs({ "false", "nil", "raise" }) do
			run({}, function(world)
				world.downloading()
				world.task("tail").finish(0, "", "")
				world.on["stop 30"] = "false"
				world.on["timer cancel 30"] = refusal
				world.on[SIGNAL] = gone
				world.window.on_cancel()
				world.take()
				eq(world.pull(), false, refusal)
				world.take()
				world.settle(30)
				world.expect({}, "the callback of a canceled timer never runs")
				eq(world.pull(), true, "its settlement frees the slot")
			end)
		end
	end)

	helpers.it("frees the slot when the canceled timer comes due", function()
		run({}, function(world)
			world.downloading()
			world.task("tail").finish(0, "", "")
			world.on["timer cancel 30"] = "false"
			world.on["timer observe 30"] = "false"
			world.on[SIGNAL] = gone
			world.window.on_cancel()
			world.take()
			eq(world.fire(30), true)
			world.expect({})
			eq(world.pull(), true)
		end)
	end)
end)

helpers.describe("MLX download timer stop, part 2", function()
	helpers.it("needs no stop for a timer the scheduler already settled", function()
		run({}, function(world)
			world.downloading()
			handle_of(world, 3).timer = nil
			world.window.on_cancel()
			local journal = table.concat(world.take(), "\n")
			eq(journal:find("timer cancel 3\n", 1, true), nil)
			helpers.assert_contains(journal, "timer cancel 30\n")
		end)
	end)

	helpers.it("runs no cleanup for a process another path already settled", function()
		run({}, function(world)
			world.downloading()
			world.window.on_cancel()
			world.task("tail").finish(15, "", "")
			world.on["timer cancel 0.25"] = "false"
			world.on["timer observe 0.25"] = "false"
			world.on[SIGNAL] = gone
			eq(world.pull(), false)
			world.take()
			eq(world.fire(0.25), true)
			world.expect({}, "the settled process is not signaled again")
			eq(world.pull(), true)
		end)
	end)

	helpers.it("drops the unsettled check of an ended tail once the poll found the end", function()
		run({}, function(world)
			world.downloading()
			world.task("tail").finish(0, "", "")
			world.files[EXIT] = "0"
			world.on["stop 0.5"] = "false"
			eq(world.fire(0.5), false)
			eq(world.fire(3), true)
			world.server.success()
			world.take()
			eq(handle_of(world, 0.5).timer, nil, "the completion stopped it")
			eq(world.pull(), true)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Refused Starts =======
-- =================================
-- =================================

helpers.describe("MLX download timer start", function()
	helpers.it("stops a timer that was refused after it became live", function()
		for _, answer in ipairs({
			function(handle) return handle, false end,
			function(handle) return handle, nil end,
			function(handle) return handle, 1 end,
		}) do
			run({}, function(world)
				world.pull()
				world.task("launcher").emit("__DLPID__:4242\n", "")
				world.on["timer arm 3"] = answer
				world.take()
				eq(world.task("launcher").finish(0, "", ""), false)
				eq(table.concat(world.take(), "\n", 3, 5), "timer arm 3\n"
					.. "log error: MLX download 'poll' timer acquisition was refused.\ntimer cancel 3")
			end)
		end
	end)

	helpers.it("treats a scheduler that raises or returns no handle as a refusal", function()
		for _, answer in ipairs({ "raise", "false", "nil", function() return "timer", true end,
			function() return {}, true end }) do
			run({}, function(world)
				world.pull()
				world.task("launcher").emit("__DLPID__:4242\n", "")
				world.on["timer arm 3"] = answer
				world.take()
				eq(world.task("launcher").finish(0, "", ""), false)
				local journal = table.concat(world.take(), "\n")
				helpers.assert_contains(journal, "log error: MLX download 'poll' timer acquisition was refused.\n")
				world_support.assert_ended(journal, "poll_timer_refused")
				eq(journal:find("timer cancel 3", 1, true), nil)
			end)
		end
	end)

	helpers.it("refuses a timer that is delivered before it was handed over", function()
		run({}, function(world)
			world.downloading()
			local early
			world.once("timer arm 3", function(handle, committed)
				early = handle.callback()
				return handle, committed
			end)
			eq(world.fire(3), nil)
			eq(early, false)
			world.expect({ "open " .. EXIT .. " r", "timer arm 3" })
			eq(world.armed(), "3 30")
		end)
	end)

	helpers.it("retains a refused timer that cannot be stopped either", function()
		run({}, function(world)
			world.downloading()
			world.on["timer arm 3"] = function(handle) return handle, false end
			world.on["timer cancel 3"] = "false"
			world.on["stop 3"] = nil
			world.on[SIGNAL] = gone
			world.fire(3)
			world.task("tail").finish(15, "", "")
			eq(world.pull(), false, "the live timer still belongs to the first download")
			world.on["timer cancel 3"] = nil
			world.on["timer arm 3"] = nil
			eq(world.pull(), true)
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ Replacement =======
-- ==============================
-- ==============================

helpers.describe("MLX download timer replacement", function()
	helpers.it("replaces a waiting timer of the same purpose", function()
		run({}, function(world)
			world.downloading()
			world.window.on_resolve()
			world.take()
			eq(world.window.on_resolve(), true)
			world.expect({ "timer cancel 0.08", "timer arm 0.08" })
			eq(world.armed(), "0.08 3 30")
		end)
	end)

	helpers.it("ends the download when the waiting timer refuses to leave", function()
		run({}, function(world)
			world.downloading()
			world.window.on_resolve()
			world.on["timer cancel 0.08"] = "false"
			world.take()
			eq(world.window.on_resolve(), false)
			world.expect({
				"timer cancel 0.08",
				"timer observe 0.08",
				"log error: MLX download 'resolve' timer replacement was refused.",
				"timer cancel 0.08",
				events.MONITOR_STOPPED,
				"task terminate tail",
				"icon reset",
				"cancelled login_prompt_timer_refused",
				events.PROCESS_CLEANUP,
			})
		end)
	end)

	helpers.it("ends the download when another timer took the place meanwhile", function()
		run({}, function(world)
			world.downloading()
			world.window.on_resolve()
			world.once("timer cancel 0.08", function()
				handle_of(world, 0.08).timer = nil
				eq(world.window.on_resolve(), true)
				return true
			end)
			world.take()
			eq(world.window.on_resolve(), false)
			world.expect({
				"timer cancel 0.08",
				"timer arm 0.08",
				"log error: MLX download 'resolve' timer replacement was superseded during settlement.",
				"timer cancel 0.08",
				events.MONITOR_STOPPED,
				"task terminate tail",
				"icon reset",
				"cancelled login_prompt_timer_refused",
				events.PROCESS_CLEANUP,
			})
		end)
	end)

	helpers.it("keeps a reattached monitor's refused timers to itself", function()
		run({}, function(world)
			world.reattached()
			world.on["stop 3"] = "false"
			eq(world.fire(3), false)
			world.obj.pause_reattached_download()
			world.take()
			world.settle(3)
			world.expect({}, "a settlement under a pause waits for the resume")
			world.on["stop 3"] = nil
			eq(world.obj.resume_reattached_download(), true)
			world.expect({ "timer arm 3" })
		end)
	end)
end)
