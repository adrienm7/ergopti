--- tests/unit/ai/ui/menu/models/mutation_mlx_download/test_progress.lua

--- ==============================================================================
--- MODULE: MLX Download Progress
--- DESCRIPTION:
--- Feeds the live log to a running download and compares what the user sees: the
--- percentage, the sizes, the file count, the whole lines of the log, the gated
--- verdict, and the stall limits that end a silent download.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq

--- Returns the first update of a one-gigabyte chunk for one catalogue entry.
local function first_update(presets)
	local text
	run({ presets = presets }, function(world)
		world.downloading()
		world.task("tail").emit("__BYTES__:1000000000\n", "")
		text = table.concat(world.take(), "\n")
	end)
	return text
end





-- =======================================
-- =======================================
-- ======= 1/ Percentage and Sizes =======
-- =======================================
-- =======================================

helpers.describe("MLX download progress", function()
	helpers.it("shows the percentage of the bytes already written", function()
		run({}, function(world)
			world.downloading()
			local tail = world.task("tail")
			eq(tail.emit("__BYTES__:4999999\n", ""), true)
			world.expect({ "window update 0 | 4999999 | 1000000000 | __BYTES__:4999999\n | nil" }, "half a percent is not reached")
			eq(tail.emit("__BYTES__:5000000\n", nil), true)
			world.expect({
				"window update 1 | 5000000 | 1000000000 | __BYTES__:5000000\n | nil",
				"icon 📥 1%",
			})
			eq(tail.emit(nil, "__BYTES__:250000000\n__BYTES__:120000000\n"), true)
			world.expect({
				"window update 25 | 250000000 | 1000000000 | __BYTES__:250000000\n__BYTES__:120000000\n | nil",
				"icon 📥 25%",
			}, "the greatest figure of a chunk counts")
			eq(tail.emit("__BYTES__:9\n", ""), true)
			world.expect({
				"window update 25 | 250000000 | 1000000000 | __BYTES__:9\n | nil",
				"icon 📥 25%",
			}, "an older figure never walks the bar back")
		end)
	end)

	helpers.it("never announces a hundred percent before the end", function()
		run({}, function(world)
			world.downloading()
			world.task("tail").emit("__BYTES__:1000000000\n", "")
			world.expect({
				"window update 99 | 1000000000 | 1000000000 | __BYTES__:1000000000\n | nil",
				"icon 📥 99%",
			})
			world.task("tail").emit("Terminé !\n", "")
			world.expect({
				"window update 100 | 1000000000 | 1000000000 | Terminé !\n | nil",
				"icon 📥 99%",
			})
		end)
	end)

	helpers.it("widens the estimate when the download outgrows it", function()
		run({}, function(world)
			world.downloading()
			world.task("tail").emit("__BYTES__:1000000001\n", "")
			world.expect({
				"window update 66 | 1000000001 | 1524288001 | __BYTES__:1000000001\n | nil",
				"icon 📥 66%",
			}, "a small overrun adds 500 MiB")
			world.task("tail").emit("__BYTES__:10000000000\n", "")
			world.expect({
				"window update 83 | 10000000000 | 12000000000.0 | __BYTES__:10000000000\n | nil",
				"icon 📥 83%",
			}, "a large one adds a fifth of the size")
		end)
	end)

	helpers.it("counts the files the watcher reports, never zero", function()
		run({}, function(world)
			world.downloading()
			world.task("tail").emit("__FILECOUNT__:0\n", "")
			world.expect({ "window update 0 | 0 | 1000000000 | __FILECOUNT__:0\n | nil" })
			world.task("tail").emit("__FILECOUNT__:1\n__FILECOUNT__:3\n", "")
			world.expect({ "window update 0 | 0 | 1000000000 | __FILECOUNT__:1\n__FILECOUNT__:3\n | 3" })
			world.task("tail").emit("line\n", "")
			world.expect({ "window update 0 | 0 | 1000000000 | line\n | 3" }, "the count stays")
		end)
	end)
end)

helpers.describe("MLX download progress, part 2", function()
	helpers.it("sends whole lines only, whatever the line ends", function()
		run({}, function(world)
			world.downloading()
			local tail = world.task("tail")
			eq(tail.emit("ab", ""), true)
			world.expect({}, "an unfinished line waits")
			eq(tail.emit("c\r\nde\rfg", ""), true)
			world.expect({ "window update 0 | 0 | 1000000000 | abc\nde\n | nil" })
			eq(tail.emit("", ""), true)
			world.expect({})
			tail.emit("h\n", "")
			world.expect({ "window update 0 | 0 | 1000000000 | fgh\n | nil" })
		end)
	end)

	helpers.it("takes the estimate from the catalogue entry of the model", function()
		world_support.assert_catalogue_estimates(first_update)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Stall Limits =======
-- ===============================
-- ===============================

helpers.describe("MLX download stall", function()
	helpers.it("waits five minutes of silence before giving up", function()
		run({}, function(world)
			world.downloading()
			world.now = 1299
			world.fire(30)
			world.expect({ "timer arm 30" })
			world.now = 1300
			world.fire(30)
			world.expect({
				"notify <mlx.download_stalled> | <mlx.download_stalled_giving_up 5> | warning",
				"window complete false | Model B",
				"timer cancel 3",
				"task terminate tail",
				"icon reset",
				"cancelled timeout",
				events.PROCESS_CLEANUP,
			})
			eq(world.armed(), "0.25", "the exit poll and the stall timer are gone")
		end)
	end)

	helpers.it("waits two minutes only once the download is almost complete", function()
		run({}, function(world)
			world.downloading()
			world.task("tail").emit("__BYTES__:990000000\n", "")
			world.take()
			world.now = 1119
			world.fire(30)
			world.expect({ "timer arm 30" })
			world.now = 1120
			world.fire(30)
			world.expect({
				"notify <mlx.download_stalled> | <mlx.download_stalled_near_complete 2> | warning",
				"window complete false | Model B",
				"timer cancel 3",
				"task terminate tail",
				"icon reset",
				"cancelled timeout",
				events.PROCESS_CLEANUP,
			})
		end)
	end)

	helpers.it("keeps the long limit at ninety-eight percent", function()
		run({}, function(world)
			world.downloading()
			world.task("tail").emit("__BYTES__:980000000\n", "")
			world.take()
			world.now = 1200
			world.fire(30)
			world.expect({ "timer arm 30" })
		end)
	end)

	helpers.it("restarts the limit on progress, and on nothing else", function()
		for text, stalled in pairs({
			["__BYTES__:20\n"] = false, ["__FILECOUNT__:1\n"] = false, ["Terminé !\n"] = false,
			["__BYTES__:10\n"] = true, ["__FILECOUNT__:0\n"] = true, ["any other line\n"] = true,
		}) do
			run({}, function(world)
				world.downloading()
				world.task("tail").emit("__BYTES__:10\n", "")
				world.now = 1250
				world.task("tail").emit(text, "")
				world.take()
				world.now = 1300
				world.fire(30)
				local journal = table.concat(world.take(), "\n")
				eq(journal:find("cancelled timeout", 1, true) ~= nil, stalled, text)
			end)
		end
	end)
end)

helpers.describe("MLX download stall, part 2", function()
	helpers.it("gives up when the next stall check cannot be armed", function()
		run({}, function(world)
			world.downloading()
			world.on["timer arm 30"] = function(handle)
				handle.timer = nil
				return handle, false
			end
			world.fire(30)
			world.expect({
				"timer arm 30",
				"log error: MLX download 'timeout' timer acquisition was refused.",
				"timer cancel 3",
				"task terminate tail",
				"icon reset",
				"cancelled timeout_timer_refused",
				events.PROCESS_CLEANUP,
			})
		end)
	end)

	helpers.it("stops checking once the request is stale", function()
		run({}, function(world)
			world.downloading()
			world.current = false
			world.fire(30)
			world.expect({
				"timer cancel 3",
				"task terminate tail",
				"cancelled stale",
				events.PROCESS_CLEANUP,
			})
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Gated Verdict =======
-- ================================
-- ================================

helpers.describe("MLX gated download", function()
	helpers.it("shows the gated screen when the log named the refusal", function()
		for text, gated in pairs({
			["GATED repo"] = true, ["modèle privé"] = true, ["HTTP 401"] = true, ["HTTP 403"] = true,
			["HTTP 404"] = false,
		}) do
			run({}, function(world)
				world.downloading()
				world.task("tail").emit(text .. "\n", "")
				world.take()
				world.files[world_support.EXIT] = "1"
				eq(world.fire(3), false)
				helpers.assert_contains(table.concat(world.take(), "\n"),
					gated and "window complete false | Model B | gated\n" or "window complete false | Model B | nil\n", text)
			end)
		end
	end)

	helpers.it("prompts for the login, then restarts the download", function()
		run({}, function(world)
			world.downloading()
			eq(world.window.on_resolve(), true)
			world.expect({ "timer arm 0.08" })
			world.fire(0.08)
			world.expect({ "login prompt" })
			eq(world.login.options.lifecycle, nil)
			eq(world.login.options.is_authorized(), true)
			eq(world.login.options.owner.active, true)
			world.login.answer(true)
			world.expect({ "timer arm 0.3" })
			world.fire(0.3)
			world.expect({
				events.MONITOR_STOPPED,
				"task terminate tail",
				"icon reset",
				events.PROCESS_CLEANUP,
				"timer arm 0.05",
			})
		end)
	end)

	helpers.it("keeps the download when the login is dismissed or not offered", function()
		run({}, function(world)
			world.downloading()
			world.window.on_resolve()
			world.fire(0.08)
			world.take()
			world.login.answer(false)
			world.expect({})
			eq(world.armed(), "3 30")
		end)
		run({ login = false }, function(world)
			world.downloading()
			eq(world.window.on_resolve(), true)
			world.expect({})
		end)
	end)

	helpers.it("passes the requirement lifecycle to the login prompt", function()
		run({ lifecycle = true }, function(world)
			world.downloading()
			world.window.on_resolve()
			world.fire(0.08)
			eq(world.login.options.lifecycle, world.options._requirement_lifecycle)
			eq(world.login.options.owner, world.owner)
		end)
	end)
end)

helpers.describe("MLX gated download, part 2", function()
	helpers.it("ends the download when the prompt is refused", function()
		for _, refusal in ipairs({ "false", "nil", "raise" }) do
			run({}, function(world)
				world.downloading()
				world.window.on_resolve()
				world.on["login prompt"] = refusal
				world.fire(0.08)
				world_support.assert_ended(table.concat(world.take(), "\n"), "login_prompt_refused", refusal)
			end)
		end
	end)

	helpers.it("ends the download when a login timer is refused", function()
		local function refused(handle)
			handle.timer = nil
			return handle, false
		end
		run({}, function(world)
			world.downloading()
			world.on["timer arm 0.08"] = refused
			eq(world.window.on_resolve(), false)
			world.expect({
				"timer arm 0.08",
				"log error: MLX download 'resolve' timer acquisition was refused.",
				events.MONITOR_STOPPED,
				"task terminate tail",
				"icon reset",
				"cancelled login_prompt_timer_refused",
				events.PROCESS_CLEANUP,
			})
		end)
		run({}, function(world)
			world.downloading()
			world.window.on_resolve()
			world.fire(0.08)
			world.on["timer arm 0.3"] = refused
			world.take()
			world.login.answer(true)
			world.expect({
				"timer arm 0.3",
				"log error: MLX download 'prompt_retry' timer acquisition was refused.",
				events.MONITOR_STOPPED,
				"task terminate tail",
				"icon reset",
				"cancelled prompt_retry_timer_refused",
				events.PROCESS_CLEANUP,
			})
		end)
	end)
end)

helpers.describe("MLX gated download, part 3", function()
	helpers.it("stops at each step once the request is stale", function()
		run({}, function(world)
			world.downloading()
			world.current = false
			eq(world.window.on_resolve(), false)
			world.expect({
				events.MONITOR_STOPPED,
				"task terminate tail",
				"cancelled stale",
				events.PROCESS_CLEANUP,
			})
		end)
		run({}, function(world)
			world.downloading()
			world.window.on_resolve()
			world.current = false
			world.take()
			world.fire(0.08)
			world.expect({
				events.MONITOR_STOPPED,
				"task terminate tail",
				"cancelled stale",
				events.PROCESS_CLEANUP,
			})
		end)
		run({}, function(world)
			world.downloading()
			world.window.on_resolve()
			world.fire(0.08)
			world.current = false
			world.take()
			world.login.answer(true)
			world.expect({
				events.MONITOR_STOPPED,
				"task terminate tail",
				"cancelled stale",
				events.PROCESS_CLEANUP,
			})
		end)
	end)
end)
