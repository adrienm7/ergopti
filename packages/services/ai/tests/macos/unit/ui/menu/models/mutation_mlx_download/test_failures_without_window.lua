--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_failures_without_window.lua

--- ==============================================================================
--- MODULE: MLX Download Failures Without a Window
--- DESCRIPTION:
--- Runs each failing end where the progress window does not exist: the notice, the
--- icon and the caller's reason are the same, and nothing raises.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT

--- Ends one download without a window and returns the text of its journal.
--- @param act function Receives the world, brings the download to its end.
--- @return string journal
local function ended(act)
	local journal
	run({ window = false }, function(world)
		act(world)
		journal = table.concat(world.take(), "\n")
		eq(journal:find("log error: Callback", 1, true), nil, journal)
	end)
	return journal
end

helpers.describe("MLX download failure without a window", function()
	helpers.it("notifies a stalled download", function()
		local journal = ended(function(world)
			world.downloading()
			world.now = 1300
			world.fire(30)
		end)
		helpers.assert_contains(journal, "notify <mlx.download_stalled> | <mlx.download_stalled_giving_up 5> | warning")
		world_support.assert_ended(journal, "timeout")
	end)

	helpers.it("notifies a failed process, partial log line included", function()
		local journal = ended(function(world)
			world.downloading()
			world.task("tail").emit("partial", "")
			world.files[EXIT] = "1"
			world.fire(3)
		end)
		helpers.assert_contains(journal, "notify <mlx.download_failed> | <mlx.download_failed_body %s> | error")
		world_support.assert_ended(journal, "process_failed")
	end)

	helpers.it("notifies a launcher that failed, did not start or was not constructed", function()
		local failed = ended(function(world)
			world.pull()
			world.task("launcher").finish(9, "", "")
		end)
		helpers.assert_contains(failed, "notify <mlx.launcher_failed> | <mlx.launcher_failed_body 9> | error")
		world_support.assert_ended(failed, "launcher_failed")
		local refused = ended(function(world)
			world.on["running launcher"] = function() return false end
			world.pull()
		end)
		helpers.assert_contains(refused, "notify <mlx.launcher_failed> | <mlx.launcher_failed_body -1> | error")
		world_support.assert_ended(refused, "launcher_start_refused")
		local missing = ended(function(world)
			world.on["task new MLX detached download launcher | " .. world_support.SH] = "nil"
			world.pull()
		end)
		helpers.assert_contains(missing, "notify <mlx.launcher_failed> | <mlx.launcher_failed_body -1> | error")
		world_support.assert_ended(missing, "launcher_construction_failed")
	end)

	helpers.it("notifies a reattached download that failed or lost its process", function()
		local failed = ended(function(world)
			world.reattached()
			world.files[EXIT] = "1"
			world.fire(3)
		end)
		helpers.assert_contains(failed, "notify <mlx.download_failed> | <mlx.download_failed_body %s> | error")
		world_support.assert_ended(failed, "process_failed")
		local missing = ended(function(world)
			world.on["exec kill -0 4242 2>/dev/null"] = "nil"
			world.reattach()
		end)
		helpers.assert_contains(missing,
			"notify <mlx.download_interrupted> | <mlx.download_interrupted_body Model B> | error")
		world_support.assert_ended(missing, "process_missing")
	end)
end)
