--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_retry_during_completion.lua

--- ==============================================================================
--- MODULE: MLX Download Retry During Completion
--- DESCRIPTION:
--- A retry pressed at the very moment its download completes. The completed
--- download wins once its server answers: the caller hears of one success, no
--- retry follows it, and the next download finds the slot free.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local run = world_support.run
local eq = helpers.assert_eq

--- Brings a download to the point where its next poll finds a successful end.
--- @param check function Receives the world.
local function at_completion(check)
	run({}, function(world)
		world.downloading()
		world_support.stops(world, "tail")
		world.files[world_support.EXIT] = "0"
		check(world)
	end)
end

--- Acts at chosen freshness checks, counted from now.
--- @param world table
--- @param actions table Position of the check to the action run there.
local function at_checks(world, actions)
	local seen = 0
	world.on["is_current"] = function(...)
		seen = seen + 1
		if actions[seen] then actions[seen]() end
		return ...
	end
end

--- Makes the server answer while it is being started.
--- @param world table
local function server_answers_at_once(world)
	world.on["server start Model B"] = function() world.server.success("ok") end
end

--- Counts the successes the caller heard of, and starts a new journal.
--- @param world table
--- @return number count
local function successes(world)
	local count = 0
	for _, line in ipairs(world.take()) do
		if line:find("^success ") then count = count + 1 end
	end
	return count
end

helpers.describe("MLX download retry pressed as the download completes", function()
	helpers.it("gives the slot back once the server answered and the retry comes due", function()
		at_completion(function(world)
			at_checks(world, { [2] = function() world.window.on_retry() end })
			eq(world.fire(3), true, "the server is asked")
			eq(world.armed(), "0.05", "the retry waits")
			eq(world.server.success("ok"), true)
			eq(successes(world), 1)
			eq(world.fire(0.05), false, "no retry follows a success")
			eq(world.pull(), true, "the next download starts")
		end)
	end)

	helpers.it("arms no retry when the success came before the retry was accepted", function()
		at_completion(function(world)
			server_answers_at_once(world)
			at_checks(world, { [1] = function() world.fire(3) end })
			eq(world.window.on_retry(), false)
			eq(successes(world), 1)
			eq(world.armed(), "", "no retry follows a success")
			eq(world.pull(), true, "the next download starts")
		end)
	end)

	helpers.it("stops a retry still waiting when the next download is asked for", function()
		at_completion(function(world)
			server_answers_at_once(world)
			at_checks(world, {
				[1] = function() world.fire(3) end,
				[3] = function() world.window.on_retry() end,
			})
			eq(world.window.on_retry(), false)
			eq(successes(world), 1)
			eq(world.armed(), "0.05", "the first press still waits")
			eq(world.pull(), true, "the next download starts")
			eq(world.armed(), "", "nothing remains of the retry")
		end)
	end)

	helpers.it("refuses the server's answer once the retry replaced the attempt", function()
		at_completion(function(world)
			at_checks(world, {
				[2] = function() world.window.on_retry() end,
				[4] = function() eq(world.fire(0.05), true, "the second attempt starts") end,
			})
			eq(world.fire(3), true, "the server is asked")
			eq(world.server.success("ok"), false)
			eq(successes(world), 0, "the second attempt is still downloading")
			eq(world.slots(), "download=launcher tail=free")
		end)
	end)
end)
