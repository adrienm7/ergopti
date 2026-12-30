--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_session_removal_refused.lua

--- ==============================================================================
--- MODULE: MLX Download Session Removal Refused
--- DESCRIPTION:
--- Ends downloads whose session file cannot be read back. The slot stays taken,
--- and each step that ends the download tries the removal again: the field report
--- shows one refused read per attempt.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"
local START = events.LAUNCHER_STARTED[4]
local REFUSED = "log error: Callback 'MLX download session read' raised."

--- Runs one ending over an unreadable session and counts its removal attempts.
--- @param act function Brings the download to its end; receives the world.
--- @param reason string Reason the caller receives.
--- @param attempts number Expected attempts.
local function ends_after(act, reason, attempts)
	run({ lifecycle = true }, function(world)
		world_support.stops(world, "launcher")
		world_support.stops(world, "tail")
		world.on["content " .. world_support.SESSION .. " *a"] = "raise"
		act(world)
		local journal = world.take()
		world_support.assert_ended(table.concat(journal, "\n"), reason)
		local count = 0
		for _, line in ipairs(journal) do
			if line == REFUSED then count = count + 1 end
		end
		eq(count, attempts)
		eq(table.concat(journal, "\n"):find("requirement settle", 1, true), nil,
			"the download keeps its slot while its session file remains")
	end)
end

--- Starts a download up to its live log tail, whatever its session file answers.
--- @param world table
local function download(world)
	world.on["content " .. world_support.SESSION .. " *a"] = nil
	world.downloading()
	world.on["content " .. world_support.SESSION .. " *a"] = "raise"
end

helpers.describe("MLX download unreadable session", function()
	helpers.it("is tried again by every step of a pause", function()
		ends_after(function(world)
			world.pull()
			eq(world.pause(), true)
		end, "script_paused", 4)
	end)

	helpers.it("is tried again when a pause ends a waiting retry", function()
		ends_after(function(world)
			world.pull()
			world.window.on_retry()
			world.pause()
		end, "script_paused", 6)
	end)

	helpers.it("is tried again once the exit file proved the process ended", function()
		ends_after(function(world)
			download(world)
			world.files[EXIT] = "1"
			world.pause()
		end, "script_paused", 6)
	end)

	helpers.it("is tried again once the process is gone", function()
		ends_after(function(world)
			download(world)
			world.on[SIGNAL] = world_support.exits(72)
			world.pause()
		end, "script_paused", 6)
	end)

	helpers.it("is tried again when the caller left as the window opened", function()
		ends_after(function(world)
			world.once(events.LAUNCHER_STARTED[1], function(...)
				world.current = false
				return ...
			end)
			eq(world.pull(), false)
		end, "stale", 4)
	end)
end)

helpers.describe("MLX download unreadable session of a refused launcher", function()
	helpers.it("is tried again when the user cancels as a waiting timer is stopped", function()
		ends_after(function(world)
			world.on[START] = "false"
			world.once("icon 📥 0%", function() world.window.on_resolve() end)
			world.once("timer cancel 0.08", function(...)
				world.window.on_cancel()
				return ...
			end)
			eq(world.pull(), false)
		end, "user_cancelled", 3)
	end)

	helpers.it("is tried again when the user cancels as the icon is reset", function()
		ends_after(function(world)
			world.on[START] = "false"
			local resets = 0
			world.on["icon reset"] = function(...)
				resets = resets + 1
				if resets == 2 then world.window.on_cancel() end
				return ...
			end
			eq(world.pull(), false)
		end, "user_cancelled", 3)
	end)
end)
