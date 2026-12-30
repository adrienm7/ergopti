--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_replaced_attempt.lua

--- ==============================================================================
--- MODULE: MLX Download Replaced Attempt
--- DESCRIPTION:
--- A retry whose window could not open leaves the first window on screen. Its
--- cancel button ends the second attempt too: a late report of that attempt
--- changes nothing, and the cleanup of its process stays armed.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local PID_LINE = "__DLPID__:4242\n"
local HALF = "__BYTES__:500000000\n"
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local SECOND_TAIL = "task new MLX download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4322.log"

--- Restarts a download whose second window is refused, up to its running launcher.
--- @param check function Receives the world and the cancel button of the first window.
local function restarted(check)
	run({}, function(world)
		world.downloading()
		world.on[SIGNAL] = world_support.exits(72)
		local first = world.window
		world.on[events.SECOND_LAUNCH[5]] = "false"
		first.on_retry()
		world.task("tail").finish(15, "", "")
		eq(world.fire(0.05), true, "the second attempt starts")
		world.task("launcher").emit(PID_LINE, "")
		world.take()
		check(world, first.on_cancel)
	end)
end

--- Checks that the second attempt ended once and its process is still being ended.
--- @param world table
local function ended_once(world)
	local journal = table.concat(world.take(), "\n")
	world_support.assert_ended(journal, "user_cancelled")
	local _, signals = journal:gsub("signal TERM", "")
	eq(signals, 1, "the process is signaled once")
	helpers.assert_nil(journal:find("timer cancel 0.25", 1, true))
	eq(world.armed(), "0.25", "the process cleanup stays armed")
end

helpers.describe("MLX download second attempt behind the first window", function()
	helpers.it("ignores the log that arrives after the cancellation", function()
		restarted(function(world, cancel)
			world.task("launcher").finish(0, "", "")
			cancel()
			ended_once(world)
			eq(world.task("tail").emit(HALF, ""), false)
			world.expect({})
			eq(world.armed(), "0.25")
		end)
	end)

	helpers.it("ends once when the cancellation meets a refused log tail", function()
		restarted(function(world, cancel)
			world.on[SECOND_TAIL] = function()
				cancel()
				return false
			end
			eq(world.task("launcher").finish(0, "", ""), false)
			ended_once(world)
		end)
	end)

	helpers.it("reads no more buffered log after the cancellation", function()
		restarted(function(world, cancel)
			world.once(events.TAIL_STARTED[2], function(...)
				world.task("tail").emit(HALF, "")
				world.task("tail").emit("__BYTES__:900000000\n", "")
				return ...
			end)
			world.once("icon 📥 50%", function() cancel() end)
			eq(world.task("launcher").finish(0, "", ""), false)
			ended_once(world)
		end)
	end)

	helpers.it("looks for no exit file when the cancellation meets the end of the log", function()
		restarted(function(world, cancel)
			world.task("launcher").finish(0, "", "")
			world.task("tail").finish(0, "", "")
			world.once("before MLX download tail_done timer callback", function() cancel() end)
			eq(world.fire(0.5), nil)
			ended_once(world)
		end)
	end)
end)

helpers.describe("MLX download retry inside another step", function()
	helpers.it("leaves nothing of the attempt that replaced a completed one", function()
		run({}, function(world)
			world.downloading()
			world_support.stops(world, "tail")
			local opened = 0
			world.files[EXIT] = "0"
			world.on["open " .. EXIT .. " r"] = function(...)
				opened = opened + 1
				if opened == 2 then
					world.window.on_retry()
					eq(world.fire(0.05), true, "the retry starts while the exit code is read")
				end
				return ...
			end
			eq(world.fire(3), false)
			eq(world.task("launcher").emit(PID_LINE, ""), false, "the completion revoked the download")
		end)
	end)

	helpers.it("leaves a completed tail unread when the retry could not see it stopped", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit(PID_LINE, "")
			world.on["running tail"] = "raise"
			world.once(events.TAIL_STARTED[2], function(...)
				world.task("tail").emit(HALF, "")
				world.task("tail").finish(0, "", "")
				return ...
			end)
			world.once("icon 📥 50%", function() world.window.on_retry() end)
			eq(world.task("launcher").finish(0, "", ""), false)
			eq(world.slots(), "download=free tail=tail")
		end)
	end)
end)
