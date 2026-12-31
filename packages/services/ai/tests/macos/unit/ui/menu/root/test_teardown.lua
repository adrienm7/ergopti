--- tests/unit/ai/ui/menu/root/test_teardown.lua

--- ==============================================================================
--- MODULE: AI Menu Teardown
--- DESCRIPTION:
--- The quit and reload entry points of the AI menu: the MLX stop settles once
--- from the exact terminal, the owned Ollama retires, and the helper sweeps are
--- dispatched with exact argument vectors and never awaited.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

local RESET_LINE = "Invalidated LLM health status."

--- Records the settlements of one shutdown.
--- @return table seen Array of { settled, detail }.
--- @return function on_settled
local function settlements()
	local seen = {}
	return seen, function(settled, detail) seen[#seen + 1] = { settled, detail } end
end

--- Counts the health resets logged since the last world.forget().
local function resets(world)
	local count = 0
	for _, line in ipairs(world.logged("debug")) do
		if line == RESET_LINE then count = count + 1 end
	end
	return count
end





-- ======================================
-- ======================================
-- ======= 1/ MLX Server Shutdown =======
-- ======================================
-- ======================================

helpers.describe("AI menu MLX shutdown", function()
	helpers.it("refuses a settlement callback that cannot be called, before any stop", function()
		with_root({}, function(world)
			world.forget()
			helpers.assert_eq(world.menu.stop_mlx_server("later"), false)
			helpers.assert_eq(world.count("models.stop_mlx_server_if_needed"), 0)
			helpers.assert_eq(world.logged("error"),
				{ "MLX shutdown refused: settlement callback is not callable." })
		end)
	end)

	helpers.it("settles at once when no menu ever committed a models manager", function()
		with_root({ create = false }, function(world)
			local seen, on_settled = settlements()
			helpers.assert_eq(world.menu.active_models_manager(), nil)
			helpers.assert_eq(world.menu.stop_mlx_server(on_settled), true)
			helpers.assert_eq(seen, { { true, "mlx-manager-inactive" } })
			helpers.assert_eq(resets(world), 1)
			helpers.assert_eq(world.menu.stop_mlx_server(), true, "a caller without callback reads the settlement")
		end)
	end)

	helpers.it("refuses a manager without its exact stop", function()
		with_root({}, function(world)
			world.models.stop_mlx_server_if_needed = nil
			world.forget()
			local seen, on_settled = settlements()
			helpers.assert_eq(world.menu.stop_mlx_server(on_settled), false)
			helpers.assert_eq(seen, {})
			helpers.assert_eq(world.logged("error"),
				{ "MLX shutdown refused: exact stop primitive is unavailable." })
		end)
	end)

	helpers.it("owns an awaited stop until its first terminal", function()
		with_root({}, function(world)
			world.forget()
			local seen, on_settled = settlements()
			helpers.assert_eq(world.menu.active_models_manager(), world.models)
			helpers.assert_eq(world.menu.stop_mlx_server(on_settled), true)
			helpers.assert_eq(seen, {})
			helpers.assert_eq(resets(world), 0, "a requested stop has not settled yet")
			local request = world.last("models.stop_mlx_server_if_needed")
			helpers.assert_eq(request[2].kind, "shutdown")
			helpers.assert_eq(request[1]("listener gone"), true)
			helpers.assert_eq(resets(world), 1)
			helpers.assert_eq(request[1]("again"), true, "a repeated terminal answers the first one")
			helpers.assert_eq(request[2].on_cancel("late"), true)
			helpers.assert_eq(seen, { { true, "listener gone" } })
			helpers.assert_eq(resets(world), 1)
		end)
	end)

	helpers.it("answers false to a synchronous caller until the stop settles", function()
		with_root({}, function(world)
			world.forget()
			helpers.assert_eq(world.menu.stop_mlx_server(), false)
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)
end)

helpers.describe("AI menu MLX shutdown: other terminals", function()
	helpers.it("reports a canceled stop as unsettled and keeps the health", function()
		with_root({}, function(world)
			world.forget()
			local seen, on_settled = settlements()
			world.menu.stop_mlx_server(on_settled)
			local request = world.last("models.stop_mlx_server_if_needed")
			helpers.assert_eq(request[2].on_cancel("port still bound"), false)
			helpers.assert_eq(request[1](), false)
			helpers.assert_eq(seen, { { false, "port still bound" } })
			helpers.assert_eq(resets(world), 0)
		end)
	end)

	helpers.it("names each terminal that comes without a detail", function()
		with_root({}, function(world)
			local seen, on_settled = settlements()
			world.menu.stop_mlx_server(on_settled)
			world.last("models.stop_mlx_server_if_needed")[1]()
			world.menu.stop_mlx_server(on_settled)
			world.last("models.stop_mlx_server_if_needed")[2].on_cancel()
			helpers.assert_eq(seen, { { true, "mlx-listener-absent" }, { false, "mlx-listener-cleanup-refused" } })
		end)
	end)

	helpers.it("lets a terminal reached inside the stop outrank its return", function()
		with_root({}, function(world)
			world.answers["models.stop_mlx_server_if_needed"] = function(on_stopped)
				on_stopped("inside")
				return false
			end
			world.forget()
			helpers.assert_eq(world.menu.stop_mlx_server(), true)
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("refuses a stop that raises or answers anything but true", function()
		with_root({}, function(world)
			world.forget()
			local seen, on_settled = settlements()
			world.answers["models.stop_mlx_server_if_needed"] = "yes"
			helpers.assert_eq(world.menu.stop_mlx_server(on_settled), false)
			world.answers["models.stop_mlx_server_if_needed"] = function() error("no signal", 0) end
			helpers.assert_eq(world.menu.stop_mlx_server(on_settled), false)
			helpers.assert_eq(seen, {})
			helpers.assert_eq(world.logged("error"), {
				"MLX shutdown stop was refused: yes.",
				"MLX shutdown stop was refused: no signal <traceback>",
			})
		end)
	end)

	helpers.it("turns a settlement callback that raises into an unsettled stop", function()
		with_root({}, function(world)
			world.forget()
			world.menu.stop_mlx_server(function() error("reload broke", 0) end)
			local request = world.last("models.stop_mlx_server_if_needed")
			helpers.assert_eq(request[1]("gone"), false)
			helpers.assert_eq(world.logged("error"),
				{ "MLX shutdown settlement callback failed: reload broke <traceback>" })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Owned Ollama =======
-- ===============================
-- ===============================

helpers.describe("AI menu owned Ollama retirement", function()
	helpers.it("settles at once only for a daemon that already retired", function()
		with_root({}, function(world)
			local seen, on_settled = settlements()
			world.answers["ollama.retire_owned_server"] = function() return true, "settled" end
			helpers.assert_eq(world.menu.retire_owned_ollama(on_settled), true)
			helpers.assert_eq(world.last("ollama.retire_owned_server")[1], on_settled)
			helpers.assert_eq(seen, { { true, "owned Ollama daemon already retired" } })
		end)
	end)

	helpers.it("leaves a pending retirement to its own callback", function()
		with_root({}, function(world)
			local seen, on_settled = settlements()
			world.answers["ollama.retire_owned_server"] = function() return true, "pending" end
			helpers.assert_eq(world.menu.retire_owned_ollama(on_settled), true)
			helpers.assert_eq(seen, {})
		end)
	end)

	helpers.it("reports a refused retirement without settling it", function()
		with_root({}, function(world)
			local seen, on_settled = settlements()
			world.answers["ollama.retire_owned_server"] = function() return false, "settled" end
			helpers.assert_eq(world.menu.retire_owned_ollama(on_settled), false)
			helpers.assert_eq(seen, {})
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Helper Sweeps =======
-- ================================
-- ================================

--- The executable and arguments of every spawned sweep.
local function spawned(world)
	local found = {}
	for _, call in ipairs(world.calls("shell.spawn")) do
		helpers.assert_eq(call[3], nil, "a sweep has no completion callback")
		helpers.assert_eq(call.n, 3)
		found[#found + 1] = { call[1], call[2] }
	end
	return found
end

-- The helpers still run under the oldest former name of the product.
local FORMER = require("core.fs._generated.app_dirs").migration.former_macos
local HELPER_PREFIX = FORMER[#FORMER]
local HELPER_SWEEPS = {
	{ "/usr/bin/pkill", { "-f", HELPER_PREFIX .. "_expander" } },
	{ "/usr/bin/pkill", { "-f", HELPER_PREFIX .. "_http_server" } },
}

helpers.describe("AI menu helper sweeps", function()
	helpers.it("dispatches both sweeps after retiring the owned Ollama", function()
		with_root({}, function(world)
			world.forget()
			helpers.assert_eq(world.menu.terminate_helper_processes(), true)
			helpers.assert_eq(world.order({ "ollama.stop_owned_server", "shell.spawn", "shell.start" }),
				{ "ollama.stop_owned_server", "shell.spawn", "shell.start", "shell.spawn", "shell.start" })
			helpers.assert_eq(spawned(world), HELPER_SWEEPS)
			helpers.assert_eq(world.logged("debug"), { RESET_LINE, "Helper sweep 'expander' dispatched.",
				"Helper sweep 'http-server' dispatched." })
		end)
	end)

	helpers.it("still sweeps when the owned Ollama refuses or raises", function()
		with_root({}, function(world)
			world.forget()
			world.answers["ollama.stop_owned_server"] = false
			helpers.assert_eq(world.menu.terminate_helper_processes(), false)
			world.answers["ollama.stop_owned_server"] = function() error("daemon lost", 0) end
			helpers.assert_eq(world.menu.terminate_helper_processes(), false)
			helpers.assert_eq(world.count("shell.start"), 4)
			helpers.assert_eq(world.logged("error"), { "pcall 'owned Ollama retirement' failed: daemon lost" })
		end)
	end)

	helpers.it("stops the MTPLX servers of a runtime that was loaded", function()
		with_root({}, function(world)
			package.loaded["ai.engine.runtimes.mtplx"] = { stop_all = world.port("mtplx.stop_all", true) }
			helpers.assert_eq(world.menu.terminate_helper_processes(), true)
			helpers.assert_eq(world.count("mtplx.stop_all"), 1)
			world.answers["mtplx.stop_all"] = false
			helpers.assert_eq(world.menu.terminate_helper_processes(), false)
			world.forget()
			world.answers["mtplx.stop_all"] = function() error("no servers", 0) end
			helpers.assert_eq(world.menu.terminate_helper_processes(), false)
			helpers.assert_eq(spawned(world), HELPER_SWEEPS)
			helpers.assert_eq(world.logged("error"), { "pcall 'MTPLX server retirement' failed: no servers" })
		end)
	end)

	helpers.it("names each sweep that cannot be created or started, and runs the next one", function()
		with_root({}, function(world)
			local cases = {
				{ function() error("no task", 0) end, "could not be created: no task <traceback>" },
				{ "handle", "could not be created: handle." },
				{ function() return nil end, "could not be created: nil." },
				{ function() return { start = true } end, nil },
				{ function() return { start = function() return "started" end } end, "could not be started: started." },
				{ function() return { start = function() error("denied", 0) end } end,
					"could not be started: denied <traceback>" },
			}
			for index, case in ipairs(cases) do
				world.forget()
				world.answers["shell.spawn"] = case[1]
				helpers.assert_eq(world.menu.terminate_helper_processes(), false, "case " .. index)
				helpers.assert_eq(spawned(world), HELPER_SWEEPS)
				if case[2] then
					helpers.assert_eq(world.logged("error"), { "Helper sweep 'expander' " .. case[2],
						"Helper sweep 'http-server' " .. case[2] })
				else
					helpers.assert_eq(#world.logged("error"), 2)
				end
			end
		end)
	end)

	helpers.it("fails when only one of the two sweeps starts", function()
		with_root({}, function(world)
			for refused = 1, 2 do
				local started = 0
				world.answers["shell.start"] = function()
					started = started + 1
					return started ~= refused
				end
				helpers.assert_eq(world.menu.terminate_helper_processes(), false)
				helpers.assert_eq(started, 2)
			end
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 4/ Orphan MLX Sweep =======
-- ===================================
-- ===================================

--- The sweeps of an orphan server listening on one port.
local function orphan_sweeps(port)
	return {
		{ "/usr/bin/pkill", { "-9", "-f", "mlx_lm.*server" } },
		{ "/bin/sh", { "-c", "/usr/sbin/lsof -nP -tiTCP:" .. port
			.. " -sTCP:LISTEN | /usr/bin/xargs /bin/kill -9 2>/dev/null" } },
	}
end

helpers.describe("AI menu orphan MLX sweep", function()
	for _, port in ipairs({ 1, 3460, 65535, "8080" }) do
		helpers.it("frees the configured port " .. tostring(port), function()
			with_root({}, function(world)
				world.forget()
				world.answers["mlx.get_port"] = port
				helpers.assert_eq(world.menu.terminate_orphan_mlx_server(), true)
				helpers.assert_eq(spawned(world), orphan_sweeps(tostring(port)))
				helpers.assert_eq(world.logged("debug"), { RESET_LINE,
					"Helper sweep 'mlx-server-processes' dispatched.", "Helper sweep 'mlx-port-listener' dispatched." })
			end)
		end)
	end

	for _, port in ipairs({ 0, 65536, 80.5, "text", -1 }) do
		helpers.it("sweeps nothing for the invalid port " .. tostring(port), function()
			with_root({}, function(world)
				world.forget()
				world.answers["mlx.get_port"] = port
				helpers.assert_eq(world.menu.terminate_orphan_mlx_server(), false)
				helpers.assert_eq(world.count("shell.spawn"), 0)
				helpers.assert_eq(world.logged("error"),
					{ "Orphan MLX sweep refused: invalid MLX port " .. tostring(port) .. "." })
			end)
		end)
	end

	helpers.it("sweeps nothing when the port cannot be read", function()
		with_root({}, function(world)
			world.forget()
			world.answers["mlx.get_port"] = function() error("99", 0) end
			helpers.assert_eq(world.menu.terminate_orphan_mlx_server(), false)
			helpers.assert_eq(world.count("shell.spawn"), 0)
		end)
	end)

	helpers.it("needs both sweeps to start and always tries both", function()
		with_root({}, function(world)
			for refused = 1, 2 do
				local started = 0
				world.answers["shell.start"] = function()
					started = started + 1
					return started ~= refused
				end
				helpers.assert_eq(world.menu.terminate_orphan_mlx_server(), false)
				helpers.assert_eq(started, 2)
			end
		end)
	end)
end)
