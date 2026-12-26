--- tests/unit/ai/ui/menu/models/mutation_mlx_download/reattached/test_restart.lua

--- ==============================================================================
--- MODULE: MLX Reattached Download Cancellation
--- DESCRIPTION:
--- Cancels or restarts a download taken back after a reload: the process is ended
--- by its verified identity, the session is removed only while it is still the
--- observed one, and a restart becomes a new download once nothing is left.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local exits = world_support.exits
local tail_stops = world_support.stops

--- Reattaches, with a tail and a process that stop when they are told to.
--- @param world table
--- @param fields table|nil Session fields.
local function reattached(world, fields)
	world.reattached(fields)
	tail_stops(world)
	world.on[SIGNAL] = exits(72)
end





-- ==========================
-- ==========================
-- ======= 1/ Restart =======
-- ==========================
-- ==========================

helpers.describe("MLX reattached download restart", function()
	helpers.it("becomes a new download once the old process is gone", function()
		run({}, function(world)
			world.reattached()
			eq(world.window.on_retry_start(), true)
			eq(world.window.on_retry(), true)
			world.expect({
				"abort cleared",
				"timer cancel 3",
				"task terminate tail",
				events.PROCESS_CLEANUP,
			})
			eq(world.window.on_retry(), false)
			world.expect({})
			eq(world.task("tail").finish(15, "", ""), false)
			world.expect({ events.PROCESS_SIGNALLED })
			world.on[SIGNAL] = exits(72)
			eq(world.fire(0.25), true)
			world.expect({
				events.PROCESS_SIGNALLED,
				"remove unchanged /tmp/hs_mlx_active_download.json",
				events.SCRIPTS_WRITTEN,
				events.SESSION_PUBLISHED,
				events.LAUNCHER_STARTED,
			})
			eq(world.obj.has_reattached_download(), false)
			eq(world.slots(), "download=launcher tail=free")
		end)
	end)

	helpers.it("restarts after its own callback when nothing is left to stop", function()
		run({}, function(world)
			reattached(world)
			eq(world.window.on_retry(), true)
			eq(world.slots(), "download=free tail=reattached")
			eq(world.fire(0.25), true)
			eq(world.slots(), "download=launcher tail=free")
			eq(world.armed(), "")
			local journal = table.concat(world.take(), "\n")
			eq(journal:find("terminal ", 1, true), nil, "the monitor passes its slot on without a verdict")
			world.detach()
			eq(world.armed(), "3 30")
		end)
	end)

	helpers.it("reports a session that names no repository", function()
		run({}, function(world)
			reattached(world, { repo = false })
			world.window.on_retry()
			local journal = table.concat(world.take(), "\n")
			world_support.assert_ended(journal, "retry_unavailable")
			helpers.assert_contains(journal, "notify <mlx.download_failed> | ")
			world.fire(0.25)
			eq(world.slots(), "download=free tail=free")
			eq(world.pull(), true)
		end)
	end)

	helpers.it("does not restart into the window of another download", function()
		run({}, function(world)
			world.reattached()
			world.window.on_retry()
			world.task("tail").finish(15, "", "")
			world.on[SIGNAL] = exits(72)
			world.session = world.session + 1
			world.take()
			eq(world.fire(0.25), true)
			world.expect({
				events.PROCESS_SIGNALLED,
				"remove unchanged /tmp/hs_mlx_active_download.json",
				"log debug: MLX progress presentation superseded; stale UI effects suppressed (session=1).",
			})
			eq(world.slots(), "download=free tail=free")
		end)
	end)
end)

helpers.describe("MLX reattached download restart, part 2", function()
	helpers.it("waits for a tail that has not stopped", function()
		run({}, function(world)
			world.reattached()
			world.on[SIGNAL] = exits(72)
			world.window.on_retry()
			world.expect({ "timer cancel 3", "task terminate tail", events.PROCESS_CLEANUP })
			eq(world.fire(0.25), true)
			world.expect({
				"task terminate tail",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer arm 0.25",
			})
			tail_stops(world)
			eq(world.fire(0.25), true)
			eq(world.slots(), "download=launcher tail=free")
		end)
	end)

	helpers.it("lets a cancellation replace a pending restart", function()
		run({}, function(world)
			world.reattached()
			world.window.on_retry()
			world.take()
			eq(world.window.on_cancel(), false, "the closed owner no longer answers its window")
			eq(world.armed(), "0.25")
		end)
	end)

	helpers.it("runs without a window", function()
		run({ window = false }, function(world)
			world.reattached()
			world.files[EXIT] = "1"
			tail_stops(world)
			eq(world.fire(3), false)
			eq(world.slots(), "download=free tail=free")
		end)
	end)
end)
