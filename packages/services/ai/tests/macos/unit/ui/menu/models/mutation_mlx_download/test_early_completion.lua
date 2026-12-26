--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_early_completion.lua

--- ==============================================================================
--- MODULE: MLX Download Early Completion
--- DESCRIPTION:
--- Completes a task inside its own construction or start, while the request goes
--- stale. The buffered completion is then the only proof that the task ended, so
--- it alone may free the slot the unreadable task still holds.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local SIGNAL = "signal TERM pid=4242 script='/tmp/hs_mlx_dl_4321.py'"

--- Completes one task inside a native event that also makes the request stale.
--- @param kind string launcher or tail.
--- @param event string Native event.
--- @param act function Brings the download to that event.
local function completes_stale(kind, event, act)
	run({ lifecycle = true }, function(world)
		world.on[SIGNAL] = world_support.exits(72)
		world.on["running " .. kind] = "raise"
		world.once(event, function(...)
			world.task(kind).emit("late\n", "")
			eq(world.task(kind).finish(0, "", ""), true, "the completion is buffered")
			world.current = false
			return ...
		end)
		act(world)
		local journal = table.concat(world.take(), "\n")
		world_support.assert_ended(journal, "stale", event)
		eq(journal:find("late", 1, true), nil, event)
		eq(world.slots(), "download=free tail=free", event)
		eq(world.armed(), "", event)
		helpers.assert_contains(journal, "\nrequirement settle")
		local named = false
		for _, label in ipairs(world.labels) do
			if label:find("^MLX .*buffered " .. kind .. " completion$") then
				named = true
			end
		end
		eq(named, true, event .. " guards the buffered completion under its label")
	end)
end

helpers.describe("MLX download early stale completion", function()
	helpers.it("frees the slot of a launcher that completed inside its construction or start", function()
		for _, event in ipairs({ events.LAUNCHER_STARTED[3], events.LAUNCHER_STARTED[4] }) do
			completes_stale("launcher", event, function(world) eq(world.pull(), false) end)
		end
	end)

	helpers.it("frees the slot of a tail that completed inside its construction or start", function()
		for _, event in ipairs(events.TAIL_STARTED) do
			completes_stale("tail", event, function(world)
				world.pull()
				world.task("launcher").emit("__DLPID__:4242\n", "")
				eq(world.task("launcher").finish(0, "", ""), false)
			end)
		end
	end)
end)
