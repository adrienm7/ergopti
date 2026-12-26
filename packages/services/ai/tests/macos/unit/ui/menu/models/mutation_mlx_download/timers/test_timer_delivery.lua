--- tests/unit/ai/ui/menu/models/mutation_mlx_download/timers/test_timer_delivery.lua

--- ==============================================================================
--- MODULE: MLX Download Timer Delivery
--- DESCRIPTION:
--- Delivers owned timers late, twice or inside another callback, as a run loop
--- re-entered by a dialog does. The owner leaves its slot by itself once the last
--- timer is settled, and counts every callback that is still on the stack.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local run = world_support.run
local eq = helpers.assert_eq
local gone = world_support.exits(72)
local EXIT = world_support.EXIT
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"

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

helpers.describe("MLX download late timer", function()
	helpers.it("settles a requirement when the last canceled timer comes due", function()
		run({ lifecycle = true }, function(world)
			world.downloading()
			world.task("tail").finish(0, "", "")
			world.on["timer cancel 30"] = "false"
			world.on["timer observe 30"] = "false"
			world.on[SIGNAL] = gone
			world.window.on_cancel()
			local cancelled = table.concat(world.take(), "\n")
			eq(cancelled:find("requirement settle", 1, true), nil, "the live timer still belongs to the download")
			eq(world.fire(30), true)
			world.expect({ "requirement settle" })
		end)
	end)

	helpers.it("settles a requirement when the refused stop of a canceled timer ends", function()
		run({ lifecycle = true }, function(world)
			world.downloading()
			world.task("tail").finish(0, "", "")
			world.on["timer cancel 30"] = "raise"
			world.on[SIGNAL] = gone
			world.window.on_cancel()
			world.take()
			world.settle(30)
			world.expect({ "requirement settle" })
		end)
	end)

	helpers.it("answers a repeated delivery without running the callback again", function()
		run({}, function(world)
			world.downloading()
			world.window.on_resolve()
			local prompt = latest(world, 0.08)
			world.fire(0.08)
			world.take()
			eq(prompt.callback(), true)
			world.expect({})
		end)
	end)

	helpers.it("names the timer whose settlement cannot be observed", function()
		run({}, function(world)
			world.downloading()
			world.on["stop 3"] = "false"
			world.on["timer observe 3"] = "raise"
			world.fire(3)
			world.expect({
				"timer observe 3",
				"log error: Callback 'MLX download poll timer settlement observation' raised.",
			})
		end)
	end)

	helpers.it("names the timer that cannot be canceled or armed", function()
		run({}, function(world)
			world.downloading()
			world.on["timer cancel 30"] = "raise"
			world.window.on_cancel()
			helpers.assert_contains(table.concat(world.take(), "\n"),
				"log error: Callback 'MLX download timeout timer cancellation' raised.\n")
		end)
		run({}, function(world)
			world.downloading()
			world.on["timer arm 3"] = "raise"
			world.fire(3)
			helpers.assert_contains(table.concat(world.take(), "\n"),
				"log error: Callback 'MLX download poll timer acquisition' raised.\n")
		end)
	end)
end)

helpers.describe("MLX download nested callbacks", function()
	helpers.it("parks every timer that comes due under a pause", function()
		run({}, function(world)
			world.reattached()
			world.task("tail").finish(0, "", "")
			world.obj.pause_reattached_download()
			world.fire(3)
			world.fire(0.5)
			eq(world.armed(), "")
			eq(world.obj.resume_reattached_download(), true)
			eq(world.armed(), "0.5 3")
		end)
	end)

	helpers.it("counts a timer callback that runs inside another callback", function()
		run({}, function(world)
			world.reattached()
			local settled
			world.once("window update 0 | 0 | 1000000000 | x\n | nil", function()
				world.fire(3)
				settled = world.obj.pause_reattached_download()
			end)
			world.task("tail").emit("x\n", "")
			eq(settled, false, "the log callback is still on the stack")
			eq(world.obj.pause_reattached_download(), true)
		end)
	end)

	helpers.it("counts a log callback that runs inside a timer callback", function()
		run({}, function(world)
			world.reattached()
			local settled
			world.once("open " .. EXIT .. " r", function(...)
				world.task("tail").emit("x\n", "")
				settled = world.obj.pause_reattached_download()
				return ...
			end)
			world.fire(3)
			eq(settled, false, "the poll is still on the stack")
		end)
	end)

	helpers.it("counts a timer armed inside the arming of another", function()
		run({}, function(world)
			world.reattached()
			local settled
			world.once("timer arm 3", function(...)
				world.task("tail").finish(0, "", "")
				settled = world.obj.pause_reattached_download()
				return ...
			end)
			world.fire(3)
			eq(settled, false)
		end)
	end)

	helpers.it("keeps no timer of an attempt that a retry replaced while it was armed", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			world.once("timer arm 3", function(...)
				world.window.on_retry()
				return ...
			end)
			eq(world.task("launcher").finish(0, "", ""), false)
			eq(world.armed():find("3", 1, true), nil)
		end)
	end)
end)
