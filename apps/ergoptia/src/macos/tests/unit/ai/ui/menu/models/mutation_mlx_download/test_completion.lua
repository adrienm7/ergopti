--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_completion.lua

--- ==============================================================================
--- MODULE: MLX Download Completion
--- DESCRIPTION:
--- Ends a detached download through its exit file: the poll and the ended tail
--- both find it, the code decides between the server start and the failure
--- notice, and the caller learns one terminal result only.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.mlx_download_world")
local events = require("tests.support.ai.models_mutation.mlx_download_events")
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





-- ============================
-- ============================
-- ======= 1/ Exit File =======
-- ============================
-- ============================

helpers.describe("MLX download exit file", function()
	helpers.it("polls every three seconds until the file appears", function()
		run({}, function(world)
			world.downloading()
			eq(world.fire(3), nil)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer arm 3",
			})
			eq(world.armed(), "3 30")
		end)
	end)

	helpers.it("installs the model and starts its server on a zero exit", function()
		run({}, function(world)
			world.downloading()
			world.task("tail").emit("last words", "")
			world.files[EXIT] = "0"
			eq(world.fire(3), true)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer cancel 30",
				"task terminate tail",
				events.EXIT_CODE_READ,
				events.SESSION_REMOVED,
				"icon reset",
				"window update 0 | 0 | 1000000000 | last words | nil",
				events.INSTALLED_NOTICE,
				events.SERVER_STARTED,
			})
			eq(world.armed(), "")
			eq(world.server.options, world.options, "the server start keeps the caller's authority")
			eq(world.files[world_support.SESSION], nil)
			eq(world.files[EXIT], nil)
			eq(world.task("tail").finish(0, "", ""), true)
			world.expect({})
			eq(world.slots(), "download=free tail=free")
			eq(world.server.success("ready", nil), true)
			world.expect({ "success ready | nil" })
			eq(world.server.success("again"), false)
			eq(world.server.failure("late"), false)
			world.expect({})
			eq(world.pull(), true, "the slot is free again")
		end)
	end)

	helpers.it("reports a failed process, and only once", function()
		run({}, function(world)
			eq(finish(world, "1"), false)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer cancel 30",
				"task terminate tail",
				events.EXIT_CODE_READ,
				events.SESSION_REMOVED,
				"icon reset",
				"window complete false | Model B | nil",
				"notify <mlx.download_failed> | <mlx.download_failed_body %s> | error",
				"cancelled process_failed",
			})
			eq(world.task("tail").finish(0, "", ""), false)
			world.expect({})
			eq(world.slots(), "download=free tail=free")
		end)
	end)

	helpers.it("reads an unreadable code as a failure", function()
		run({}, function(world)
			eq(finish(world, "garbage"), false)
			helpers.assert_contains(table.concat(world.take(), "\n"), "cancelled process_failed")
		end)
		run({}, function(world)
			eq(finish(world, "0\n1"), true, "the first line is the code")
			helpers.assert_contains(table.concat(world.take(), "\n"), "server start Model B")
		end)
	end)
end)

helpers.describe("MLX download exit file, part 2", function()
	helpers.it("finds the file half a second after the tail ended", function()
		run({}, function(world)
			world.downloading()
			eq(world.task("tail").finish(0, "", ""), true)
			world.expect({ "timer arm 0.5" })
			eq(world.slots(), "download=free tail=free")
			eq(world.fire(0.5), nil)
			world.expect({ "open /tmp/hs_mlx_dl_4321.log.exit r" })
			eq(world.armed(), "3 30", "the poll goes on")
		end)
		run({}, function(world)
			world.downloading()
			world.task("tail").finish(0, "", "")
			world.files[EXIT] = "0"
			world.take()
			eq(world.fire(0.5), true)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				events.MONITOR_STOPPED,
				events.EXIT_CODE_READ,
				events.SESSION_REMOVED,
				"icon reset",
				events.INSTALLED_NOTICE,
				events.SERVER_STARTED,
			})
		end)
	end)

	helpers.it("cancels a pending tail check when the poll finds the file first", function()
		run({}, function(world)
			world.downloading()
			world.task("tail").finish(0, "", "")
			world.files[EXIT] = "0"
			world.fire(3)
			eq(world.armed(), "")
		end)
	end)

	helpers.it("ends the download when a probe of the file raises", function()
		run({}, function(world)
			world.downloading()
			world.on["open " .. EXIT .. " r"] = "raise"
			eq(world.fire(3), false)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"log error: Callback 'MLX download exit-file poll' raised.",
				"timer cancel 30",
				"task terminate tail",
				"icon reset",
				"cancelled exit_file_probe_failed",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"log error: Callback 'MLX detached-download cleanup exit-file probe open' raised.",
				"log error: MLX detached-download cleanup exit-file probe raised: injected refusal at open /tmp/hs_mlx_dl_4321.log.exit r.",
				"timer arm 0.25",
			})
		end)
		run({}, function(world)
			world.downloading()
			world.task("tail").finish(0, "", "")
			world.take()
			world.once("open " .. EXIT .. " r", "raise")
			eq(world.fire(0.5), true)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"log error: Callback 'MLX download exit-file probe' raised.",
				events.MONITOR_STOPPED,
				"icon reset",
				"cancelled exit_file_probe_failed",
				events.PROCESS_CLEANUP,
			})
		end)
	end)
end)

helpers.describe("MLX download exit file, part 3", function()
	helpers.it("ends the download when a found file does not close", function()
		for _, delay in ipairs({ 3, 0.5 }) do
			for _, refusal in ipairs({ "raise", "false", "nil" }) do
				run({}, function(world)
					world.downloading()
					world.task("tail").finish(0, "", "")
					world.files[EXIT] = "0"
					world.once("close " .. EXIT .. " r", refusal)
					world.take()
					eq(world.fire(delay), true)
					local journal = table.concat(world.take(), "\n")
					helpers.assert_contains(journal, "cancelled exit_file_probe_failed\n")
					eq(journal:find("server start", 1, true), nil, refusal)
				end)
			end
		end
	end)

	helpers.it("ends the download when the exit code cannot be read", function()
		run({}, function(world)
			world.downloading()
			world.files[EXIT] = "0"
			local opened = 0
			world.on["open " .. EXIT .. " r"] = function(handle)
				opened = opened + 1
				if opened == 2 then return nil, "Permission denied", 13 end
				return handle
			end
			eq(world.fire(3), false)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer cancel 30",
				"task terminate tail",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"log error: MLX download exit file open was refused: Permission denied.",
				"task terminate tail",
				"icon reset",
				"cancelled exit_file_read_failed",
			})
		end)
		for hook, refusals in pairs({ ["content " .. EXIT .. " *l"] = { "raise", "nil" },
			["close " .. EXIT .. " r"] = { "raise", "false", "nil" } }) do
			for _, refusal in ipairs(refusals) do
				run({}, function(world)
					world.downloading()
					world.files[EXIT] = "0"
					local probed = hook:find("^content") ~= nil
					world.on[hook] = function(...)
						if not probed then
							probed = true
							return ...
						end
						if refusal == "raise" then error("refused", 0) end
						if refusal == "false" then return false end
						return nil
					end
					eq(world.fire(3), false)
					helpers.assert_contains(table.concat(world.take(), "\n"),
						"cancelled exit_file_read_failed", hook .. " " .. refusal)
				end)
			end
		end
	end)
end)

helpers.describe("MLX download exit file, part 4", function()
	helpers.it("runs one completion for two notices of the same end", function()
		run({}, function(world)
			world.downloading()
			world.files[EXIT] = "0"
			world.on["task terminate tail"] = function()
				world.task("tail").finish(15, "", "")
				world.on["task terminate tail"] = nil
				return true
			end
			eq(world.fire(3), true)
			local starts = 0
			for _, event in ipairs(world.take()) do
				if event == "server start Model B" then starts = starts + 1 end
			end
			eq(starts, 1)
			eq(world.slots(), "download=free tail=free")
		end)
	end)

	helpers.it("stops the exit poll once the request is stale", function()
		run({}, function(world)
			world.downloading()
			world.current = false
			eq(world.fire(3), nil)
			world.expect({
				"timer cancel 30",
				"task terminate tail",
				"cancelled stale",
				events.PROCESS_CLEANUP,
			})
		end)
		run({}, function(world)
			world.downloading()
			world.task("tail").finish(0, "", "")
			world.take()
			world.current = false
			eq(world.fire(0.5), nil)
			world.expect({
				events.MONITOR_STOPPED,
				"cancelled stale",
				events.PROCESS_CLEANUP,
			})
		end)
	end)

	helpers.it("ends the download when the next exit poll cannot be armed", function()
		run({}, function(world)
			world.downloading()
			world.on["timer arm 3"] = function(handle)
				handle.timer = nil
				return handle, false
			end
			eq(world.fire(3), true)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer arm 3",
				"log error: MLX download 'poll' timer acquisition was refused.",
				"timer cancel 30",
				"task terminate tail",
				"icon reset",
				"cancelled poll_timer_refused",
				events.PROCESS_CLEANUP,
			})
		end)
	end)
end)

helpers.describe("MLX download exit file, part 5", function()
	helpers.it("ends the download when the tail check cannot be armed", function()
		run({}, function(world)
			world.downloading()
			world.on["timer arm 0.5"] = function(handle)
				handle.timer = nil
				return handle, false
			end
			eq(world.task("tail").finish(0, "", ""), false)
			world.expect({
				"timer arm 0.5",
				"log error: MLX download 'tail_done' timer acquisition was refused.",
				events.MONITOR_STOPPED,
				"icon reset",
				"cancelled tail_completion_timer_refused",
				events.PROCESS_CLEANUP,
			})
		end)
	end)

	helpers.it("publishes nothing when the request goes stale while the code is read", function()
		run({}, function(world)
			world.downloading()
			world.files[EXIT] = "0"
			world.on["remove " .. EXIT] = function() world.current = false end
			eq(world.fire(3), false)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer cancel 30",
				"task terminate tail",
				events.EXIT_CODE_READ,
				"task terminate tail",
				"cancelled stale",
			})
			world.task("tail").finish(15, "", "")
			world.current = true
			eq(world.pull(), true, "the slot is free again")
		end)
	end)
end)
