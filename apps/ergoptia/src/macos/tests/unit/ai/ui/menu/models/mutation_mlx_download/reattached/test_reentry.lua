--- tests/unit/ai/ui/menu/models/mutation_mlx_download/reattached/test_reentry.lua

--- ==============================================================================
--- MODULE: MLX Download Authority
--- DESCRIPTION:
--- Withdraws the caller's request at every single freshness check of a download,
--- in each order native callbacks can arrive, and re-enters the downloader from
--- its own effects. A withdrawn download ends once, as stale, and leaves nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local gone = world_support.exits(72)

--- Makes both tasks stop as soon as they are terminated, and the process gone.
--- @param world table
local function all_stops(world)
	for _, kind in ipairs({ "launcher", "tail" }) do
		world.on["task terminate " .. kind] = function()
			world.task(kind).running = false
			return true
		end
	end
	world.on[SIGNAL] = gone
end





-- =====================================
-- =====================================
-- ======= 1/ Re-entrant Monitor =======
-- =====================================
-- =====================================

helpers.describe("MLX reattached download re-entry", function()
	helpers.it("ends as cancelled when the user cancels while the exit code is read", function()
		run({}, function(world)
			world.reattached()
			all_stops(world)
			world.files[EXIT] = "0"
			world.once("content " .. EXIT .. " *l", function()
				world.window.on_cancel()
				return nil
			end)
			world.take()
			eq(world.fire(3), false)
			local terminals = {}
			for _, event in ipairs(world.take()) do terminals[#terminals + 1] = event:match("^terminal (.*)") end
			eq(table.concat(terminals, ","), "false | user_cancelled")
		end)
	end)

	helpers.it("replaces a restart asked while the exit code is read by the failure", function()
		run({}, function(world)
			world.reattached()
			all_stops(world)
			world.files[EXIT] = "0"
			world.once("content " .. EXIT .. " *l", function()
				world.on["open " .. EXIT .. " r"] = function() return nil, "Permission denied", 13 end
				world.window.on_retry()
				return nil
			end)
			world.take()
			eq(world.fire(3), false)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"task terminate tail",
				events.PROBE_REFUSED,
				"timer arm 0.25",
				events.REATTACHED_FAILURE_NOTICE,
				"terminal false | exit_file_read_failed",
				events.PROBE_REFUSED,
			})
		end)
	end)

	helpers.it("publishes nothing when a pause arrives while the poll is retired", function()
		run({}, function(world)
			world.reattached()
			world.task("tail").finish(0, "", "")
			world.files[EXIT] = "0"
			world.once("timer cancel 3", function()
				eq(world.obj.pause_reattached_download(), false)
				return true
			end)
			world.take()
			eq(world.fire(0.5), true)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer cancel 3",
				events.REATTACHED_CLEANED,
				"log info: Reattach: download finished (exit=0).",
			})
			eq(world.obj.has_reattached_download(), false)
		end)
	end)
end)

helpers.describe("MLX reattached download re-entry, part 2", function()
	helpers.it("keeps the slot when the cleanup timer of a restart refuses to stop", function()
		run({}, function(world)
			world.reattached()
			world.window.on_retry()
			world.on[SIGNAL] = gone
			world.on["timer cancel 0.25"] = "false"
			world.take()
			eq(world.task("tail").finish(15, "", ""), false)
			world.expect({
				events.PROCESS_SIGNALLED,
				"timer cancel 0.25",
				"timer observe 0.25",
				"remove unchanged /tmp/hs_mlx_active_download.json",
			})
			eq(world.slots(), "download=free tail=reattached")
			world.on["timer cancel 0.25"] = nil
		end)
	end)

	helpers.it("leaves its slot after a cancellation inside its own progress", function()
		run({}, function(world)
			world.reattached()
			all_stops(world)
			world.once("icon 📥 50%", function() world.window.on_cancel() end)
			eq(world.task("tail").emit("__BYTES__:500000000\n", ""), true)
			world.fire(0.25)
			eq(world.slots(), "download=free tail=free")
		end)
	end)

	helpers.it("waits for the exit file again when a stale poll was dropped", function()
		run({}, function(world)
			world.reattached()
			world.current = false
			world.fire(3)
			world.current = true
			world.obj.pause_reattached_download()
			world.task("tail").finish(0, "", "")
			eq(world.obj.resume_reattached_download(), true)
			world.take()
			eq(world.fire(0), true)
			world.expect({ "open " .. EXIT .. " r", "timer arm 0.25" })
			world.on["timer arm 0.25"] = function(handle)
				handle.timer = nil
				return handle, false
			end
			eq(world.fire(0.25), false)
			world.on["timer arm 0.25"] = nil
			eq(world.obj.resume_reattached_download(), true)
			world.files[EXIT] = "0"
			eq(world.fire(0), true)
			eq(world.obj.has_reattached_download(), false)
		end)
	end)
end)
