--- tests/unit/ai/engine/mlx/deps/test_deps_deadline_waiters.lua

--- ==============================================================================
--- MODULE: Callers Of A Timed-Out MLX Install
--- DESCRIPTION:
--- Every caller waiting for an install that timed out hears it failed, even
--- when one of them pauses the script from inside its own answer.
---
--- ROOT CAUSE ENCODED:
--- The deadline forgot the callers a pause kept it from answering, where an
--- ordinary failure keeps them for the next resume.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.mlx_deps_world_fixture")

-- constants.toml: llm.dependency_bootstrap_timeout_ms
local DEADLINE_SEC = 1800

helpers.describe("the callers of an MLX install that timed out", function()
	helpers.it("are all answered once, across the pause of one of them", World.scoped(function(world, checker)
		local heard = {}
		World.start(world, checker, function(ok) heard[#heard + 1] = "first=" .. tostring(ok); world.pause() end)
		checker.check_and_install_deps(function(ok) heard[#heard + 1] = "second=" .. tostring(ok) end)
		world.running(DEADLINE_SEC)[1].fire()
		helpers.assert_eq(heard, { "first=false" }, "nothing more is said while paused")
		world.task().finish(143)
		helpers.assert_true(world.owner.pause(), "the ended process settles the pause")
		world.resume()
		helpers.assert_eq(heard, { "first=false", "second=false" })
		helpers.assert_eq(#world.tasks, 1, "a timed-out install is not run again by itself")
		helpers.assert_true(checker.install_for_selection(), "and the next selection may start")
	end))
end)
