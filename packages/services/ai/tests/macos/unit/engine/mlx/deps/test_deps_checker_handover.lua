--- tests/unit/ai/engine/mlx/deps/test_deps_checker_handover.lua

--- ==============================================================================
--- MODULE: MLX Dependency Checker Handover
--- DESCRIPTION:
--- A launch gives way to a successor or to a newer pause: the end of a process
--- that never started frees nobody else's slot, and a replay cut by a pause is
--- left whole to the resume that follows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Launch = require("tests.support.ai.mlx_launch_fixture")
local scenario = Launch.scenario

local LEFT = "MLX dependency bootstrap replay left to the newer pause."

helpers.describe("MLX checker handing its slot over", function()
	helpers.it("ignores the late end of a process that never started", scenario(nil, function(world)
		world.refuse_timer = true
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.results, { false })
		world.refuse_timer = false
		helpers.assert_true(world.select())
		world.tasks[1].finish(143, "", "")
		helpers.assert_true(world.checker.is_task_running(), "its successor still runs")
		helpers.assert_eq(world.results, { false }, "its successor still owes its verdict")
	end))

	helpers.it("leaves a replay a second pause interrupts to the next resume", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.pause()
		world.tasks[1].finish(143, "", "")
		world.publish_pause()
		world.on["wrapper.create"] = function()
			world.on["wrapper.create"] = nil
			world.pause()
		end
		local errors = #world.logged("error")
		world.resume()
		helpers.assert_eq(#world.tasks, 1, "the interrupted replay starts nothing")
		helpers.assert_eq(world.results, {}, "the caller waits for the next resume")
		helpers.assert_eq(#world.logged("error"), errors, "a newer pause is no failure")
		helpers.assert_contains(table.concat(world.logged("debug"), "\n"), LEFT)
		world.publish_pause()
		world.resume()
		helpers.assert_eq(#world.tasks, 2)
		Launch.install_files(world)
		world.tasks[2].finish(0, "", "")
		helpers.assert_eq(world.results, { true })
	end))
end)
