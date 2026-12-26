--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_completion_server.lua

--- ==============================================================================
--- MODULE: MLX Download Completion
--- DESCRIPTION:
--- Ends a detached download through its exit file: the poll and the ended tail
--- both find it, the code decides between the server start and the failure
--- notice, and the caller learns one terminal result only.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT

--- Brings one download to its end with the given exit code.
--- @param world table
--- @param code string Content of the exit file.
--- @return any result Result of the exit poll.
local function finish(world, code)
	world.downloading()
	world.files[EXIT] = code
	return world.fire(3)
end





-- ==================================
-- ==================================
-- ======= 1/ Server Handover =======
-- ==================================
-- ==================================

helpers.describe("MLX downloaded model server", function()
	helpers.it("passes a server failure to the caller", function()
		run({}, function(world)
			finish(world, "0")
			world.task("tail").finish(0, "", "")
			world.take()
			eq(world.server.failure("port_busy"), true)
			world.expect({ "cancelled port_busy" })
			eq(world.server.success("late"), false)
			world.expect({})
			eq(world.pull(), true)
		end)
		run({}, function(world)
			finish(world, "0")
			world.take()
			eq(world.server.failure(), true)
			world.expect({ "cancelled server_start_failed" })
		end)
	end)

	helpers.it("accepts a server that answers while it is being started", function()
		run({}, function(world)
			world.downloading()
			world.files[EXIT] = "0"
			world.on["server start Model B"] = function()
				eq(world.server.success("ready", 7), true)
				eq(world.server.failure("too late"), true)
				world.event("server returned")
				return true
			end
			eq(world.fire(3), true)
			local journal = world.take()
			eq(journal[#journal - 1], "server returned", "the caller learns it after the dispatch")
			eq(journal[#journal], "success ready | 7")
		end)
		run({}, function(world)
			world.downloading()
			world.files[EXIT] = "0"
			world.on["server start Model B"] = function()
				eq(world.server.failure("no port"), true)
				eq(world.server.success("too late"), true)
				return true
			end
			eq(world.fire(3), true)
			local journal = world.take()
			eq(journal[#journal], ("%s no port"):format("cancelled"))
		end)
	end)

	helpers.it("ends the download when the server start is refused", function()
		for _, refusal in ipairs({ "false", "nil", "raise" }) do
			run({}, function(world)
				world.downloading()
				world.files[EXIT] = "0"
				world.on["server start Model B"] = refusal
				eq(world.fire(3), false)
				local journal = table.concat(world.take(), "\n")
				world_support.assert_ended(journal, "server_start_refused", refusal)
				world.task("tail").finish(0, "", "")
				eq(world.pull(), true)
				eq(world.server.success("late"), false)
			end)
		end
	end)
end)

helpers.describe("MLX downloaded model server, part 2", function()
	helpers.it("starts no server when the model cache cannot be invalidated", function()
		for _, refusal in ipairs({ "false", "raise" }) do
			run({}, function(world)
				world.downloading()
				world.files[EXIT] = "0"
				world.on["cache invalidated"] = refusal
				eq(world.fire(3), false)
				local journal = table.concat(world.take(), "\n")
				world_support.assert_ended(journal, "cache_invalidation_failed", refusal)
				eq(journal:find("server start", 1, true), nil)
				world.task("tail").finish(0, "", "")
				eq(world.pull(), true)
			end)
		end
		run({}, function(world)
			world.downloading()
			world.files[EXIT] = "0"
			world.on["cache invalidated"] = "nil"
			eq(world.fire(3), true, "a cache owner without an answer did not refuse")
		end)
	end)

	helpers.it("starts no server for a request that went stale during the install", function()
		run({}, function(world)
			world.downloading()
			world.files[EXIT] = "0"
			world.on["cache invalidated"] = function()
				world.current = false
				return true
			end
			eq(world.fire(3), false)
			local journal = world.take()
			eq(journal[#journal], "cache invalidated")
		end)
	end)

	helpers.it("cancels instead of publishing a success that arrived too late", function()
		run({}, function(world)
			finish(world, "0")
			world.take()
			world.current = false
			eq(world.server.success("ready"), false)
			world.expect({
				"cancelled stale",
				"task terminate tail",
			})
		end)
	end)

	helpers.it("reports the caller's own refusal or error", function()
		run({}, function(world)
			finish(world, "0")
			world.take()
			world.on["success ready"] = "false"
			eq(world.server.success("ready"), false)
		end)
		run({}, function(world)
			finish(world, "0")
			world.take()
			world.on["success ready"] = "raise"
			eq(world.server.success("ready"), false)
			world.expect({
				"success ready",
				"log error: Callback 'MLX download success' raised.",
			})
			world.task("tail").finish(0, "", "")
			eq(world.pull(), true)
		end)
	end)
end)

helpers.describe("MLX downloaded model server, part 3", function()
	helpers.it("works for a caller without callbacks", function()
		run({}, function(world)
			eq(world.obj.pull_model("Model B", "org/model-b"), true)
			world.detach()
			world.files[EXIT] = "0"
			eq(world.fire(3), true)
			eq(world.server.options, nil)
			eq(world.server.success(), true)
		end)
	end)

	helpers.it("guards every boundary of a nominal end under its own label", function()
		run({}, function(world)
			world.downloading()
			world.labels = {}
			world.task("tail").emit("__BYTES__:500000000\n", "")
			world.task("tail").finish(0, "", "")
			world.files[EXIT] = "0"
			world.fire(0.5)
			world.server.success()
			local seen, ordered = {}, {}
			for _, label in ipairs(world.labels) do
				if not seen[label] then
					seen[label] = true
					ordered[#ordered + 1] = label
				end
			end
			table.sort(ordered)
			world.journal = ordered
			world.expect({
				"MLX download completion icon reset",
				"MLX download exit file open",
				"MLX download exit-code read",
				"MLX download exit-file close",
				"MLX download exit-file probe",
				"MLX download exit-file probe close",
				"MLX download exit-file removal",
				"MLX download freshness check",
				"MLX download poll timer cancellation",
				"MLX download progress icon",
				"MLX download session close",
				"MLX download session open",
				"MLX download session read",
				"MLX download session removal",
				"MLX download success",
				"MLX download tail completion callback",
				"MLX download tail stream callback",
				"MLX download tail_done timer acquisition",
				"MLX download tail_done timer callback",
				"MLX download timeout timer cancellation",
				"MLX downloaded-model cache invalidation",
				"MLX downloaded-model server dispatch",
				"MLX downloaded-model server success callback",
				"MLX downloaded-model server terminal callback",
			})
		end)
	end)
end)
