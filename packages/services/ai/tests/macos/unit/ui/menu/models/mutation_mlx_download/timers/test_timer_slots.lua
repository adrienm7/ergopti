--- tests/unit/ai/ui/menu/models/mutation_mlx_download/timers/test_timer_slots.lua

--- ==============================================================================
--- MODULE: MLX Download Timer Slots
--- DESCRIPTION:
--- Re-enters the arming, the stop and the delivery of a download's timers. Each
--- purpose keeps one timer: a refused, dead or settled one neither blocks the
--- next timer of its purpose nor the next download.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local gone = world_support.exits(72)

--- Returns the latest scheduler handle of one delay.
--- @param world table
--- @param delay number
--- @return table handle
local function latest(world, delay)
	for index = #world.timers, 1, -1 do
		if world.timers[index].delay == delay then return world.timers[index] end
	end
	error("no timer of " .. delay)
end





-- =========================
-- =========================
-- ======= 1/ Arming =======
-- =========================
-- =========================

helpers.describe("MLX download timer being armed", function()
	helpers.it("reports a second timer of the same purpose as a refused replacement", function()
		run({}, function(world)
			world.downloading()
			world.once("timer arm 0.08", function(...)
				eq(world.window.on_resolve(), false)
				return ...
			end)
			world.window.on_resolve()
			local journal = table.concat(world.take(), "\n")
			helpers.assert_contains(journal,
				"log error: MLX download 'resolve' timer replacement was refused.\n")
			helpers.assert_nil(journal:find("superseded during settlement", 1, true))
		end)
	end)

	helpers.it("answers the delivery of a timer whose arming raised", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.on["timer arm 0.25"] = "raise"
			world.window.on_cancel()
			world.take()
			eq(latest(world, 0.25).callback(), false)
			world.expect({}, "the scheduler never handed that timer over")
		end)
	end)

	helpers.it("arms a process cleanup for a launcher that ends as a dead one is refused", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.once("timer arm 0.25", function(handle)
				handle.timer = nil
				return handle, true
			end)
			world.once("log error: MLX download 'cleanup' timer acquisition was refused.", function()
				world.task("launcher").finish(15, "", "")
			end)
			world.take()
			world.window.on_cancel()
			local arms = 0
			for _, event in ipairs(world.take()) do
				if event == "timer arm 0.25" then arms = arms + 1 end
			end
			eq(arms, 2, "the dead timer does not pass for an armed cleanup")
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Delivery =======
-- ===========================
-- ===========================

helpers.describe("MLX download timer delivery", function()
	helpers.it("ignores a stall check that settled before the log tail ended", function()
		run({}, function(world)
			world.downloading()
			world.on["timer cancel 30"] = "false"
			world.on["timer observe 30"] = "false"
			world.files[world_support.EXIT] = "0"
			world.fire(3)
			local stall = latest(world, 30)
			stall.timer = nil
			world.task("tail").finish(0, "", "")
			world.take()
			eq(stall.callback(), false)
			world.expect({})
		end)
	end)

	helpers.it("answers a cleanup that finds its process already settled", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.on[SIGNAL] = gone
			world.once("task terminate launcher", function(...)
				world.task("launcher").finish(15, "", "")
				return ...
			end)
			world.window.on_cancel()
			world.take()
			eq(world.fire(0.25), true)
			world.expect({}, "the settled process is not signaled again")
		end)
	end)

	helpers.it("keeps the cleanup timer armed while the process was being signaled", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.window.on_cancel()
			world.once(SIGNAL, function(...)
				world.task("launcher").finish(15, "", "")
				return ...
			end)
			world.take()
			eq(world.fire(0.25), true)
			world.expect({ events.PROCESS_CLEANUP }, "one cleanup timer, not two")
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 3/ Retry Timer =======
-- ==============================
-- ==============================

helpers.describe("MLX download retry timer", function()
	helpers.it("lets go of a download canceled as its retry comes due", function()
		run({}, function(world)
			world.pull()
			world.window.on_retry()
			world.task("launcher").finish(15, "", "")
			world.once("before MLX download retry timer callback", function() world.window.on_cancel() end)
			world.take()
			eq(world.fire(0.05), false)
			world_support.assert_ended(table.concat(world.take(), "\n"), "user_cancelled")
			eq(world.pull(), true, "the slot is free again")
		end)
	end)

	helpers.it("stops the retry timer again when its first stop was refused", function()
		for _, refusal in ipairs({ "raise", "false", "nil" }) do
			run({}, function(world)
				world.pull()
				world.window.on_retry()
				world.once("timer cancel 0.05", refusal)
				world.window.on_cancel()
				eq(world.armed(), "", "no retry stays due after the cancellation")
			end)
		end
	end)

	helpers.it("stops a refused retry timer before the next download", function()
		run({}, function(world)
			world.pull()
			world.on["timer arm 0.05"] = function(handle) return handle, false end
			world.once("timer cancel 0.05", "false")
			world.window.on_retry()
			world.task("launcher").finish(15, "", "")
			eq(world.armed(), "0.05", "the scheduler still holds the refused timer")
			eq(world.pull(), true)
			eq(world.armed(), "")
		end)
	end)
end)
