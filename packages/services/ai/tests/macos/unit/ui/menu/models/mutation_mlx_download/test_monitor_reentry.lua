--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_monitor_reentry.lua

--- ==============================================================================
--- MODULE: MLX Download Monitor Re-entry
--- DESCRIPTION:
--- The user cancels, or the caller leaves, at the very moment the
--- log monitor arms itself or looks for the exit file: the monitor steps back and
--- adds nothing to what was asked.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local SECOND_EXIT = "/tmp/hs_mlx_dl_4322.log.exit"
local TAIL_START = "task start tail | MLX download log tail"

--- Counts the journal lines that contain one text since the last call.
--- @param world table
--- @param text string
--- @return number count
--- @return string journal
local function count(world, text)
	local found, journal = 0, world.take()
	for _, line in ipairs(journal) do
		if line:find(text, 1, true) then found = found + 1 end
	end
	return found, table.concat(journal, "\n")
end

--- Restarts a download from its window, up to the running second launcher.
--- @param world table
--- @return table first_window Window of the first attempt.
local function restarted(world)
	world.pull()
	local first_window = world.window
	first_window.on_retry()
	world.task("launcher").finish(15, "", "")
	world.fire(0.05)
	eq(world.slots(), "download=launcher tail=free")
	return first_window
end

helpers.describe("MLX download monitor re-entry", function()
	helpers.it("arms no new poll when the user cancels during the exit-file probe", function()
		run({}, function(world)
			world.downloading()
			world.once("open " .. EXIT .. " r", function()
				world.window.on_cancel()
				return nil
			end)
			eq(world.fire(3), false)
			local polls, journal = count(world, "timer arm 3")
			eq(polls, 0)
			world_support.assert_ended(journal, "user_cancelled")
		end)
	end)

	helpers.it("arms no new poll when the first window cancels during the probe of the second attempt", function()
		run({}, function(world)
			local first_window = restarted(world)
			world.detach()
			world.take()
			world.once("open " .. SECOND_EXIT .. " r", function()
				first_window.on_cancel()
				return nil
			end)
			eq(world.fire(3), false)
			local polls, journal = count(world, "timer arm 3")
			eq(polls, 0)
			world_support.assert_ended(journal, "user_cancelled")
		end)
	end)
end)

helpers.describe("MLX download monitor re-entry, part 2", function()
	helpers.it("signals the process once when the first window cancels as the early end of the log is handled", function()
		run({}, function(world)
			local first_window = restarted(world)
			world.on[TAIL_START] = function()
				world.task("tail").finish(0, "", "")
				return true
			end
			world.once("after MLX download buffered tail completion", function() first_window.on_cancel() end)
			world.take()
			eq(world.detach(), false)
			local signals, journal = count(world, "signal TERM pid=4242")
			eq(signals, 1)
			world_support.assert_ended(journal, "user_cancelled")
		end)
	end)

	helpers.it("reports no running monitor to a caller that left while it was armed", function()
		for _, position in ipairs({ 2, 3 }) do
			run({}, function(world)
				world.pull()
				world.on[TAIL_START] = function()
					local checks = 0
					world.on.is_current = function()
						checks = checks + 1
						return checks ~= position
					end
					return true
				end
				eq(world.detach(), false, "check " .. position)
				local _, journal = count(world, "")
				world_support.assert_ended(journal, "stale", "check " .. position)
			end)
		end
	end)
end)
