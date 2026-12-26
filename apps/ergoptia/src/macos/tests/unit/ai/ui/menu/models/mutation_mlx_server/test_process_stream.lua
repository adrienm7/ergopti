--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_process_stream.lua

--- ==============================================================================
--- MODULE: MLX Server Output
--- DESCRIPTION:
--- Streams the output of a launched server: readiness banners, process groups and
--- model-loading crashes. Asserts what the user, the log and the callers receive.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")

--- Launches Model-A and drops the launch trace.
--- @param world table
--- @param opts table|nil
--- @return table server
--- @return table owner
local function launch(world, opts)
	local server = F.launch(world, "Model-A", opts)
	world.forget()
	return server, world.obj._server_lifecycle_owner
end

--- Launches Model-A, makes it ready and leaves one caller queued on it, so the
--- output that follows is still wanted.
--- @param world table
--- @return table server
local function launch_wanted(world)
	local server = F.launch_ready(world, "Model-A")
	world.obj._server_waiters = { { on_success = function() world.note("queued ready") end } }
	return server
end





-- ================================
-- ================================
-- ======= 1/ Output Stream =======
-- ================================
-- ================================

helpers.describe("MLX server output stream", function()
	F.it("logs each line of both outputs and keeps streaming", function(world)
		local server = launch(world)
		helpers.assert_eq(server.stream("one\r\ntwo\n\n", "three"), true)
		F.expect_list(world.logs, { "debug MLX server stream chunk (15 bytes).", "debug MLX server: one",
			"debug MLX server: two", "debug MLX server: three" })
		world.forget()
		helpers.assert_eq(server.stream(nil, nil), true)
		F.expect_list(world.logs, {})
		F.expect_trace(world, {})
	end)

	F.it("reports the process group of the launched server only", function(world)
		local server = launch(world)
		server.stream("[MLX] Server started with PID 41 PGID 42.\nServer started with PID 1 PGID 2", "")
		helpers.assert_eq(#world.pgids, 1)
		helpers.assert_eq(world.pgids[1], "42")
		world.api.set_active_server_pgid = nil
		helpers.assert_eq(server.stream("[MLX] Server started with PID 41 PGID 43.", ""), true)
		helpers.assert_eq(#world.pgids, 1)
	end)

	F.it("publishes readiness on each listener banner", function(world)
		for _, banner in ipairs({ "x Starting httpd at 127.0.0.1", "INFO: Uvicorn running on http",
			"INFO: Application startup complete." }) do
			local server = launch(world)
			server.stream("Starting", "")
			helpers.assert_eq(world.obj._server_ready, false)
			server.stream("", banner)
			helpers.assert_eq(world.obj._server_ready, true, banner)
			helpers.assert_eq(world.trace[#world.trace], "Model-A ready")
			local events = #world.trace
			world.obj._server_waiters = { { on_success = function() world.note("queued ready") end } }
			helpers.assert_eq(server.stream(banner, ""), true)
			helpers.assert_eq(#world.trace, events)
			world.obj.stop_server_if_needed()
			server.complete(15)
			world.probes[#world.probes].complete(1, "")
		end
	end)

	F.it("stops streaming and retires the server when nobody waits for it", function(world)
		local current = true
		local server = launch(world, { is_current = function() return current end })
		current = false
		helpers.assert_eq(server.stream("line", ""), false)
		F.expect_trace(world, { "Model-A cancelled stale", "terminate server" })
		F.expect_log(world, "debug MLX server: line", 0)
		helpers.assert_eq(server.stream("line", ""), false)
		helpers.assert_eq(#world.trace, 2)
	end)

	F.it("stops streaming when another server took the owner slot", function(world)
		local server = launch(world)
		world.obj._server_owner = {}
		helpers.assert_eq(server.stream("line", ""), false)
		F.expect_trace(world, { "Model-A cancelled server_start_failed" })
		helpers.assert_eq(server.stream("line", ""), false)
		F.expect_log(world, "debug MLX server: line", 0)
	end)

	F.it("retires a ready server when a stream handler raises", function(world)
		local server = launch_wanted(world)
		world.api.set_active_server_pgid = function() error("pgid", 0) end
		helpers.assert_eq(server.stream("[MLX] Server started with PID 41 PGID 42.", ""), false)
		F.expect_trace(world, { "terminate server" })
		helpers.assert_eq(world.obj._server_ready, false)
		world.forget()
		helpers.assert_eq(server.stream("line", ""), false)
		F.expect_list(world.logs, {})
	end)
end)

helpers.describe("MLX server output stream (2)", function()
	F.it("leaves the readiness another server published when a stream handler raises", function(world)
		local server = launch_wanted(world)
		world.api.set_active_server_pgid = function() world.obj._server_owner = {} error("pgid", 0) end
		server.stream("[MLX] Server started with PID 41 PGID 42.", "")
		helpers.assert_eq(world.obj._server_ready, true)
	end)

	F.it("closes the startup when a stream handler raises", function(world)
		local server = launch(world)
		world.api.set_active_server_pgid = function() error("pgid", 0) end
		helpers.assert_eq(server.stream("[MLX] Server started with PID 41 PGID 42.", ""), false)
		F.expect_trace(world, { "Model-A cancelled server_start_failed", "terminate server" })
		helpers.assert_true(world.logs[3]:find(
			"error Async callback 'MLX server stream' raised: pgid", 1, true) == 1, world.logs[3])
		helpers.assert_eq(world.obj._server_lifecycle_owner.startup_closed, true)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Load Failures =======
-- ================================
-- ================================

local GIVING_UP = "error MLX server for ‘Model-A’ crashed — giving up. Reason: "

helpers.describe("MLX server load failures", function()
	for _, line in ipairs({ "ValueError: Received 12 parameters not in model", "Missing 3 parameters: a",
		"Unsupported model type qwen", "ModuleNotFoundError: No module", "ImportError: cannot import" }) do
		F.it("gives up on: " .. line, function(world)
			local server = launch(world)
			helpers.assert_eq(server.stream("loading\n" .. line, ""), true)
			F.expect_log(world, GIVING_UP .. line)
			F.expect_log(world, "error MLX crash for ‘Model-A’ — last 2 line(s) from MLX server stdout (full trace in "
				.. F.LOG_FILE .. "):")
			F.expect_log(world, "warn MLX server: | loading")
			F.expect_log(world, "warn MLX server: | " .. line)
			F.expect_trace(world, { "Model-A cancelled server_start_failed" })
			helpers.assert_eq(#world.notifications, 1)
			local notice = world.notifications[1]
			helpers.assert_eq(notice.n, 3)
			helpers.assert_eq(notice[1], "mlx.model_incompatible_title")
			helpers.assert_eq(notice[2], "[Model-A] incompatible")
			helpers.assert_eq(notice[3], "error")
			helpers.assert_eq(#world.load_failures, 1)
			helpers.assert_eq(world.load_failures[1][1], "Model-A")
			helpers.assert_eq(world.load_failures[1][2], false)
		end)
	end

	F.it("gives up on a failure that is the only output", function(world)
		for _, line in ipairs({ "Unsupported model type", "ModuleNotFoundError" }) do
			local server = launch(world)
			server.stream(line, "")
			F.expect_log(world, GIVING_UP .. line)
			F.expect_log(world, "error MLX crash for ‘Model-A’ — last 1 line(s) from MLX server stdout (full trace in "
				.. F.LOG_FILE .. "):")
			server.complete(1)
			world.probes[#world.probes].complete(1, "")
		end
	end)

	F.it("does not give up on output that proves nothing", function(world)
		local server = launch(world)
		server.stream("Exception in thread Thread-1 (_generate)\nReceived many parameters not in model\n"
			.. "Missing parameters\n", "")
		F.expect_trace(world, {})
		helpers.assert_eq(#world.notifications, 0)
	end)

	F.it("gives up once, even on a ready server that keeps failing", function(world)
		local server = launch_wanted(world)
		server.stream("ImportError: one", "")
		server.stream("ImportError: two", "")
		F.expect_log(world, GIVING_UP .. "ImportError: one")
		F.expect_log(world, GIVING_UP .. "ImportError: two", 0)
		helpers.assert_eq(#world.notifications, 1)
		F.expect_trace(world, {})
		F.expect_log(world, "debug MLX server: ImportError: two")
	end)

	F.it("keeps the last fifteen lines and skips blank ones in the dump", function(world)
		local server = launch_wanted(world)
		local lines = {}
		for index = 1, 15 do lines[index] = "line " .. index end
		lines[10] = "   "
		server.stream(table.concat(lines, "\n"), "")
		server.stream("ImportError: end", "")
		F.expect_log(world, "error MLX crash for ‘Model-A’ — last 15 line(s) from MLX server stdout (full trace in "
			.. F.LOG_FILE .. "):")
		F.expect_log(world, "warn MLX server: | line 1", 0)
		F.expect_log(world, "warn MLX server: | line 2")
		F.expect_log(world, "warn MLX server: | line 15")
		F.expect_log(world, "warn MLX server: |    ", 0)
		F.expect_log(world, "warn MLX server: | ImportError: end")
	end)
end)

helpers.describe("MLX server load failures (3)", function()
	F.it("stays silent for a request that asked for no notification", function(world)
		for _, silent in ipairs({ true, 1 }) do
			local server = launch(world, { silent_notifications = silent })
			local before = #world.notifications
			server.stream("ImportError", "")
			helpers.assert_eq(#world.notifications - before, silent == true and 0 or 1)
			helpers.assert_eq(world.obj._server_ready, false)
			server.complete(1)
			world.probes[#world.probes].complete(1, "")
		end
		helpers.assert_eq(#world.load_failures, 2)
	end)
end)

helpers.describe("MLX server load failures (2)", function()
	F.it("releases the caller even when the notice and the status update raise", function(world)
		world.notify_answer = function() error("notify") end
		world.load_failed_answer = function() error("status") end
		local server = launch(world)
		helpers.assert_eq(server.stream("ImportError", ""), true)
		F.expect_trace(world, { "Model-A cancelled server_start_failed" })
		world.api.mark_load_failed = nil
		server.complete(1)
		world.probes[#world.probes].complete(1, "")
		server = launch(world)
		helpers.assert_eq(server.stream("ImportError", ""), true)
		F.expect_trace(world, { "Model-A cancelled server_start_failed" })
	end)
end)
