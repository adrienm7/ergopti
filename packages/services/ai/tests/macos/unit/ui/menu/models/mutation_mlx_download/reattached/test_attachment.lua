--- tests/unit/ai/ui/menu/models/mutation_mlx_download/reattached/test_attachment.lua

--- ==============================================================================
--- MODULE: MLX Download Reattachment
--- DESCRIPTION:
--- Takes back a detached download after a Hammerspoon reload: the window and the
--- log tail return, progress goes on, the exit file decides the end, and a
--- cancellation or a restart cleans the process and the session it left.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local events = require("tests.support.ai.models_mutation.downloads.mlx_download_events")
local run = world_support.run
local eq = helpers.assert_eq
local EXIT = world_support.EXIT
local ALIVE = "exec kill -0 4242 2>/dev/null"
local gone = world_support.exits(72)
local tail_stops = world_support.stops





-- =============================
-- =============================
-- ======= 1/ Attachment =======
-- =============================
-- =============================

helpers.describe("MLX download reattachment", function()
	helpers.it("shows the window again and follows the log", function()
		run({}, function(world)
			eq(world.obj.has_reattached_download(), false)
			eq(world.reattach(), true)
			world.expect({
				events.REATTACHING,
				"exec kill -0 4242 2>/dev/null",
				"timer arm 3",
				"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_4321.log'}",
				"task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
				"task start tail | MLX reattached download log tail",
				"log success: Reattached download tail for 'Model B'.",
			})
			eq(world.slots(), "download=free tail=tail")
			eq(world.armed(), "3")
			eq(world.obj.has_reattached_download(), true)
			eq(world.window.on_resolve, nil, "a reattached download offers no login")
		end)
	end)

	helpers.it("guards every boundary of a reattachment under its own label", function()
		run({}, function(world)
			world.reattach()
			world.task("tail").emit("__BYTES__:500000000\n", "")
			tail_stops(world)
			world.files[EXIT] = "0"
			world.fire(3)
			local seen, ordered = {}, {}
			for _, label in ipairs(world.labels) do
				if not seen[label] then
					seen[label] = true
					ordered[#ordered + 1] = label
				end
			end
			world.journal = ordered
			world.expect({
				"MLX reattached freshness check",
				"MLX reattach initial icon",
				"MLX reattached exit-file probe open",
				"MLX reattached PID liveness probe",
				"MLX download poll timer acquisition",
				"MLX progress presentation show",
				"MLX reattached tail running-state probe",
				"MLX reattached tail stream callback",
				"MLX reattach progress icon",
				"MLX download poll timer callback",
				"MLX reattached exit-file probe close",
				"MLX reattached exit-file probe",
				"MLX reattached exit-code read",
				"MLX reattached exit-file close",
				"MLX reattached tail cancellation",
				"MLX reattached exit-file removal",
				"MLX reattach completion icon reset",
				"MLX reattached terminal observer",
			})
		end)
	end)

	helpers.it("refuses what is no session, and a session while a download runs", function()
		run({}, function(world)
			eq(world.obj.reattach_download(nil), false)
			eq(world.obj.reattach_download("session"), false)
			world.expect({})
			world.pull()
			world.take()
			eq(world.reattach(), false)
			world.expect({ "log warn: Cannot reattach 'Model B': another MLX download owner is active." })
			eq(world.obj.has_reattached_download(), false)
			eq(world.slots(), "download=launcher tail=free")
		end)
	end)
end)

helpers.describe("MLX download reattachment, part 2", function()
	helpers.it("refuses a new download while it is attached", function()
		run({}, function(world)
			world.reattached()
			eq(world.pull(), false)
			world.expect({
				"log warn: A model download is already running — ignoring the request for 'Model B'.",
				"window focus",
				"cancelled busy",
			})
		end)
	end)

	helpers.it("runs without the shared task table and without a window", function()
		run({ active_tasks = false, window = false }, function(world)
			eq(world.reattach(), true)
			tail_stops(world)
			world.files[EXIT] = "0"
			world.take()
			eq(world.fire(3), true)
			world.expect({
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"task terminate tail",
				events.REATTACHED_CLEANED,
				"icon reset",
				"notify <mlx.model_installed> | <mlx.model_ready Model B> | success",
				"terminal true",
				"log info: Reattach: download finished (exit=0).",
			})
			eq(world.obj.has_reattached_download(), false)
		end)
	end)

	helpers.it("works without options, and with options that carry no function", function()
		for _, options in ipairs({ false, "none", { is_current = true, on_terminal = 3 } }) do
			run({}, function(world)
				local session = world.session_left()
				eq(world.obj.reattach_download(session, options or nil), true)
				tail_stops(world)
				world.files[EXIT] = "1"
				eq(world.fire(3), false)
				eq(world.obj.has_reattached_download(), false)
				eq(table.concat(world.take(), "\n"):find("log error", 1, true), nil)
			end)
		end
	end)

	helpers.it("does not attach a stale request, and keeps the owner parked", function()
		for _, answer in ipairs({ "false", "nil", "raise", function() return 1 end }) do
			run({}, function(world)
				world.on.is_current = answer
				eq(world.reattach(), false)
				local journal = table.concat(world.take(), "\n")
				eq(journal:find("window show", 1, true), nil)
				eq(journal:find("Reattaching", 1, true), nil)
				eq(world.obj.has_reattached_download(), true)
				eq(world.slots(), "download=free tail=reattached")
			end)
		end
	end)
end)

helpers.describe("MLX download reattachment, part 3", function()
	helpers.it("ends at once when the process already finished", function()
		run({}, function(world)
			world.files[EXIT] = "0"
			eq(world.reattach(), true)
			world.expect({
				events.REATTACHING,
				events.EXIT_CODE_READ,
				"remove unchanged /tmp/hs_mlx_active_download.json",
				"icon reset",
				"notify <mlx.model_installed> | <mlx.model_ready Model B> | success",
				"terminal true",
				"log info: Reattach: download finished (exit=0).",
			})
			eq(world.obj.has_reattached_download(), false)
			eq(world.slots(), "download=free tail=free")
		end)
		run({}, function(world)
			world.files[EXIT] = "1"
			eq(world.reattach(), false)
			world.expect({
				events.REATTACHING,
				events.EXIT_CODE_READ,
				"remove unchanged /tmp/hs_mlx_active_download.json",
				"icon reset",
				"notify <mlx.download_failed> | <mlx.download_failed_body %s> | error",
				"terminal false | process_failed",
				"log info: Reattach: download finished (exit=1).",
			})
		end)
	end)

	helpers.it("reports an interrupted download when the process is gone", function()
		for _, answer in ipairs({ function() return nil, "exit", 1 end, function() return 256 end }) do
			run({}, function(world)
				world.on[ALIVE] = answer
				eq(world.reattach(), false)
				world.expect({
					events.REATTACHING,
					"exec kill -0 4242 2>/dev/null",
					"icon reset",
					"notify <mlx.download_interrupted> | <mlx.download_interrupted_body Model B> | error",
					"terminal false | process_missing",
					"remove unchanged /tmp/hs_mlx_active_download.json",
				})
				eq(world.obj.has_reattached_download(), false)
				eq(world.slots(), "download=free tail=free")
			end)
		end
		run({}, function(world)
			world.on[ALIVE] = function() return 0 end
			eq(world.reattach(), true, "an older shell answers zero")
		end)
	end)
end)

helpers.describe("MLX download reattachment, part 4", function()
	helpers.it("cancels when the process or the exit file cannot be probed", function()
		run({}, function(world)
			world.on[ALIVE] = "raise"
			eq(world.reattach(), false)
			world.expect({
				events.REATTACHING,
				"exec kill -0 4242 2>/dev/null",
				"log error: Callback 'MLX reattached PID liveness probe' raised.",
				events.PROCESS_CLEANUP,
				"icon reset",
				"notify <mlx.download_failed> | <mlx.download_failed_body %s> | error",
				"terminal false | pid_probe_failed",
			})
		end)
		run({}, function(world)
			world.on["open " .. EXIT .. " r"] = function() return nil, "Permission denied", 13 end
			eq(world.reattach(), false)
			local journal = table.concat(world.take(), "\n")
			helpers.assert_contains(journal, "log error: MLX reattached exit-file probe was refused: Permission denied.")
			eq(journal:find("exec kill", 1, true), nil, "nothing follows the unread exit file")
			helpers.assert_contains(journal,
				"\nnotify <mlx.download_failed> | <mlx.download_failed_body %s> | error\n")
			helpers.assert_contains(journal, "\nterminal false | exit_file_probe_failed")
			eq(journal:find("download_cancelled", 1, true), nil, "nobody canceled this download")
			eq(journal:find("window show", 1, true), nil)
			eq(world.armed(), "0.25", "the cleanup goes on")
		end)
	end)

	helpers.it("follows a session without a PID by its exit file alone", function()
		run({}, function(world)
			eq(world.reattach({ pid = false }), true)
			world.expect({
				"log start: Reattaching download UI for 'Model B' (PID nil)…",
				"icon 📥 …",
				"open /tmp/hs_mlx_dl_4321.log.exit r",
				"timer arm 3",
				"window show {kind=mlx_model,model=Model B,on_abort=function,on_cancel=function,on_retry=function,on_retry_start=function,terminal_cmd=tail -f '/tmp/hs_mlx_dl_4321.log'}",
				"task new MLX reattached download log tail | /usr/bin/tail | -F -n +1 /tmp/hs_mlx_dl_4321.log",
				"task start tail | MLX reattached download log tail",
				"log success: Reattached download tail for 'Model B'.",
			})
		end)
	end)

	helpers.it("names a session without a model or paths", function()
		run({}, function(world)
			eq(world.reattach({ model = false, log_path = false, exit_path = false, script_path = false }), false)
			local journal = world.take()
			eq(journal[1], "log start: Reattaching download UI for '?' (PID 4242)…")
			eq(journal[3], "timer arm 0.25", "an empty exit path is never opened")
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Progress =======
-- ===========================
-- ===========================

helpers.describe("MLX reattached progress", function()
	helpers.it("accumulates bytes and files over the chunks", function()
		run({}, function(world)
			world.reattached()
			local tail = world.task("tail")
			eq(tail.emit("__BYTES__:4999999\n", ""), true)
			world.expect({ "window update 0 | 4999999 | 1000000000 | __BYTES__:4999999\n | nil" })
			eq(tail.emit("__BYTES__:5000000\n", nil), true)
			world.expect({
				"icon 📥 1%",
				"window update 1 | 5000000 | 1000000000 | __BYTES__:5000000\n | nil",
			})
			eq(tail.emit(nil, "__BYTES__:250000000\n__BYTES__:7\n__FILECOUNT__:3\n"), true)
			world.expect({
				"icon 📥 25%",
				"window update 25 | 250000000 | 1000000000 | __BYTES__:250000000\n__BYTES__:7\n__FILECOUNT__:3\n | 3",
			})
			eq(tail.emit("__BYTES__:9\n__FILECOUNT__:0\n", ""), true)
			world.expect({
				"icon 📥 25%",
				"window update 25 | 250000000 | 1000000000 | __BYTES__:9\n__FILECOUNT__:0\n | 3",
			}, "older figures change nothing")
			eq(tail.emit("__BYTES__:1000000000\n", ""), true)
			world.expect({
				"icon 📥 99%",
				"window update 99 | 1000000000 | 1000000000 | __BYTES__:1000000000\n | 3",
			}, "only the exit code declares the end")
			eq(tail.emit("", ""), true)
			eq(tail.emit(nil, nil), true)
			world.expect({})
		end)
	end)

	helpers.it("takes the estimate from the catalogue entry of the model", function()
		local function first_update(presets)
			local text
			run({ presets = presets }, function(world)
				world.reattached()
				world.task("tail").emit("__BYTES__:1000000000\n", "")
				text = table.concat(world.take(), "\n")
			end)
			return text
		end
		world_support.assert_catalogue_estimates(first_update)
	end)

	helpers.it("ignores the log of a stale request", function()
		run({}, function(world)
			world.reattached()
			world.current = false
			eq(world.task("tail").emit("__BYTES__:500000000\n", ""), false)
			world.expect({})
		end)
	end)
end)
