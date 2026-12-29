--- tests/unit/ai/ui/menu/models/mutation_mlx_download/timers/test_timer_memory.lua

--- ==============================================================================
--- MODULE: MLX Download Timer Memory
--- DESCRIPTION:
--- A download polls every three seconds, for hours. Each timer that ended,
--- however it ended, leaves the memory while the download still runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local run = world_support.run
local eq = helpers.assert_eq

--- Hands the latest timer of one delay over to the test: the world forgets it.
--- @param world table
--- @param delay number
--- @return table handle
local function take_timer(world, delay)
	for index = #world.timers, 1, -1 do
		if world.timers[index].delay == delay then return table.remove(world.timers, index) end
	end
	error("no timer of " .. delay)
end

--- Checks that nothing keeps a timer once it ended.
--- @param world table
--- @param delay number Delay of the timer to follow.
--- @param finish function Ends the timer; receives its handle.
local function leaves_memory(world, delay, finish)
	local kept = setmetatable({}, { __mode = "k" })
	do
		local handle = take_timer(world, delay)
		kept[handle] = true
		finish(handle)
	end
	collectgarbage()
	collectgarbage()
	eq(next(kept), nil, "the ended timer is still held")
	eq(world.pull(), false, "the download still runs")
end

helpers.describe("MLX download ended timer", function()
	helpers.it("leaves the memory once delivered", function()
		run({}, function(world)
			world.downloading()
			leaves_memory(world, 3, function(handle)
				handle.timer = nil
				handle.callback()
				eq(world.armed(), "3 30", "the next poll is armed")
			end)
		end)
	end)

	helpers.it("leaves the memory once replaced", function()
		run({}, function(world)
			world.downloading()
			world.window.on_resolve()
			leaves_memory(world, 0.08, function(handle)
				world.window.on_resolve()
				eq(handle.timer, nil, "the first timer is stopped")
			end)
		end)
	end)

	helpers.it("leaves the memory once replaced after it had settled by itself", function()
		run({}, function(world)
			world.downloading()
			world.window.on_resolve()
			leaves_memory(world, 0.08, function(handle)
				handle.timer = nil
				world.window.on_resolve()
				eq(world.armed(), "0.08 3 30", "a new timer takes the place")
			end)
		end)
	end)

	helpers.it("leaves the memory when delivered after the log tail ended", function()
		run({}, function(world)
			world.downloading()
			world.on["timer cancel 30"] = "false"
			world.on["timer observe 30"] = "false"
			world.files[world_support.EXIT] = "0"
			world.fire(3)
			leaves_memory(world, 30, function(handle)
				handle.timer = nil
				world.task("tail").finish(0, "", "")
				eq(handle.callback(), false)
			end)
		end)
	end)
end)
