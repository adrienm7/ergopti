--- tests/unit/ai/ui/menu/models/mutation_mlx_download/launcher/test_launcher_output.lua

--- ==============================================================================
--- MODULE: MLX Download Task Output
--- DESCRIPTION:
--- Feeds the launcher and the log tail the output shapes a task really delivers:
--- missing streams, unfinished lines, output after a refusal. Each byte reaches
--- the window and the failure line once, and no foreign slot is freed.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local SESSION = world_support.SESSION
local TIMER_REFUSED = world_support.refuse_timer

helpers.describe("MLX download launcher output", function()
	helpers.it("forwards a chunk whose error stream is missing unchanged", function()
		run({}, function(world)
			world.pull()
			world.take()
			eq(world.task("launcher").emit("one\n", nil), true)
			world.expect({ "window update 0 | 0 | 1000000000 | one\n | nil" })
		end)
	end)

	helpers.it("reports unfinished lines of both streams apart", function()
		run({}, function(world)
			world.pull()
			world.task("launcher").emit("out", "err")
			world.take()
			world.task("launcher").finish(4, "put", "or")
			helpers.assert_contains(table.concat(world.take(), "\n"), "sentinel in final output=no): output | error.")
		end)
	end)

	helpers.it("gives the network admission the error stream of its own launcher only", function()
		run({}, function(world)
			local pushed = {}
			world.pull()
			world.on["admission push"] = function(stderr) pushed[#pushed + 1] = "<" .. tostring(stderr) .. ">" end
			world.task("launcher").finish(3, "text", nil)
			eq(table.concat(pushed), "<>")
		end)
		run({}, function(world)
			local pushed = 0
			world.pull()
			world.on["admission push"] = function() pushed = pushed + 1 end
			world.window.on_cancel()
			world.task("launcher").emit("", "late refusal")
			eq(pushed, 0, "a canceled launcher admits nothing")
		end)
	end)

	helpers.it("announces no adopted PID when there was none", function()
		run({}, function(world)
			world.pull()
			world.take()
			world.task("launcher").finish(0, "", "")
			local journal = table.concat(world.take(), "\n")
			eq(journal:find("adopted", 1, true), nil)
			world_support.assert_ended(journal, "launcher_failed")
		end)
	end)
end)

helpers.describe("MLX download launcher cleanup", function()
	helpers.it("logs one refused read of the session once", function()
		run({}, function(world)
			world.pull()
			world.once("open " .. SESSION .. " r", "nil")
			world.take()
			world.task("launcher").emit("__DLPID__:4242\n", "")
			eq(table.concat(world.take(), "\n", 1, 3), "open " .. SESSION .. " r\n"
				.. "log error: MLX download session open was refused: nil.\ntask terminate launcher")
		end)
	end)

	helpers.it("arms the cleanup again when the launcher reports or ends", function()
		for _, last in ipairs({ "emit", "finish" }) do
			run({}, function(world)
				world.pull()
				world.task("launcher").emit("__DLPID__:4242\n", "")
				world.on["timer arm 0.25"] = TIMER_REFUSED
				world.window.on_cancel()
				world.on["timer arm 0.25"] = nil
				world.take()
				if last == "emit" then world.task("launcher").emit("more\n", "")
				else world.task("launcher").finish(15, "", "") end
				world.expect({ "timer arm 0.25" })
			end)
		end
	end)

	helpers.it("names a launcher that refuses to stop after a refused start", function()
		run({}, function(world)
			world.on["running launcher"] = "raise"
			world.on["task terminate launcher"] = "false"
			world.pull()
			helpers.assert_contains(table.concat(world.take(), "\n"),
				"log error: MLX detached download launcher cancellation was refused: false.\n"
					.. "log error: Callback 'MLX detached download launcher running-state probe' raised.")
		end)
	end)
end)

helpers.describe("MLX download tail output", function()
	helpers.it("changes nothing for an empty chunk", function()
		run({}, function(world)
			world.downloading()
			world.task("tail").emit("__BYTES__:500000000\n", "")
			world.take()
			eq(world.task("tail").emit("", ""), true)
			world.expect({})
		end)
	end)

	helpers.it("recognizes a refusal at the very start of the log", function()
		for _, text in ipairs({ "gated repo", "privé", "401 Client Error", "403 Client Error" }) do
			run({}, function(world)
				world.downloading()
				world.task("tail").emit(text .. "\n", "")
				world.files[EXIT] = "1"
				world.fire(3)
				helpers.assert_contains(table.concat(world.take(), "\n"), "window complete false | Model B | gated\n", text)
			end)
		end
	end)

	helpers.it("sends the unfinished last line with the file count", function()
		run({}, function(world)
			world.downloading()
			world.task("tail").emit("__FILECOUNT__:3\nlast", "")
			world.files[EXIT] = "1"
			world.take()
			world.fire(3)
			helpers.assert_contains(table.concat(world.take(), "\n"), "window update 0 | 0 | 1000000000 | last | 3\n")
		end)
	end)

	helpers.it("keeps polling for as long as the process runs", function()
		run({}, function(world)
			world.downloading()
			for _ = 1, 3 do
				world.fire(3)
				world.expect({ "open " .. EXIT .. " r", "timer arm 3" })
			end
		end)
	end)
end)

helpers.describe("MLX download tail end", function()
	helpers.it("frees only its own slot when the tail ends", function()
		run({}, function(world)
			world.downloading()
			world.deps.active_tasks.download_tail = { kind = "stranger" }
			world.task("tail").finish(0, "", "")
			eq(world.slots(), "download=free tail=stranger")
		end)
		run({ active_tasks = false }, function(world)
			world.downloading()
			eq(world.task("tail").finish(0, "", ""), true)
			world.expect({ "timer arm 0.5" })
		end)
	end)

	helpers.it("frees the shared slot of a tail that did not start", function()
		run({}, function(world)
			world.pull()
			world.on[events.TAIL_STARTED[2]] = "false"
			world_support.stops(world)
			world.detach()
			eq(world.slots(), "download=free tail=free")
		end)
	end)

	helpers.it("names a tail or an exit file that raises at the end", function()
		run({}, function(world)
			world.downloading()
			world.on["task terminate tail"] = "raise"
			world.files[EXIT] = "0"
			eq(world.fire(3), true)
			helpers.assert_contains(table.concat(world.take(), "\n"),
				"log error: MLX download log tail cancellation was refused: injected refusal at task terminate tail.")
		end)
		for delay, label in pairs({ [3] = "MLX download exit-file poll close",
			[0.5] = "MLX download exit-file probe close" }) do
			run({}, function(world)
				world.downloading()
				world.task("tail").finish(0, "", "")
				world.files[EXIT] = "0"
				world.once("close " .. EXIT .. " r", "raise")
				world.fire(delay)
				helpers.assert_contains(table.concat(world.take(), "\n"), "log error: Callback '" .. label .. "' raised.")
			end)
		end
	end)
end)

helpers.describe("MLX download buffered boundaries", function()
	--- Lists the guarded labels of a download whose callbacks all arrive early.
	local function early_labels()
		local seen = {}
		run({}, function(world)
			world.once(events.LAUNCHER_STARTED[4], function(...)
				world.task("launcher").emit("one\n__DLPID__:4242\n", "")
				world.task("launcher").finish(0, "", "")
				return ...
			end)
			world.once(events.TAIL_STARTED[2], function(...)
				world.task("tail").emit("two\n", "")
				world.task("tail").finish(0, "", "")
				return ...
			end)
			world.pull()
			world.files[EXIT] = "0"
			world.fire(0.5)
			world.server.failure("no port")
			for _, label in ipairs(world.labels) do seen[label] = true end
		end)
		return seen
	end

	helpers.it("guards buffered output and the server's failure under their own labels", function()
		local seen = early_labels()
		for _, label in ipairs({
			"MLX buffered launcher stream", "MLX buffered launcher completion",
			"MLX download buffered tail stream", "MLX download buffered tail completion",
			"MLX downloaded-model server failure callback", "MLX downloaded-model server terminal callback",
		}) do
			eq(seen[label], true, label)
		end
	end)
end)
