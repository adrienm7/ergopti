--- tests/unit/ai/ui/menu/models/mutation_mlx_manager/test_mutation_mlx_manager_probe_failures.lua

--- ==============================================================================
--- MODULE: MLX Import Probe Failures
--- DESCRIPTION:
--- What the user is told when the MLX runtime does not import: an installation
--- still running, no runtime, a failed installation and a broken one each get
--- their own answer, and a request never survives any of them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.mlx_manager_world")

local with_world = Fixture.with_world
local PYTHON = Fixture.VENV .. "/bin/python"

--- Requests a model with a changed dependency checker, then fails the probe.
--- @param change table Checker members to set.
--- @param inspect function Receives (world, cancels, answer).
--- @param failure table|nil { code, stdout, stderr }, a bare exit 1 by default.
--- @param prepare function|nil Changes the world first.
local function fail_probe(change, inspect, failure, prepare)
	with_world(function(world)
		for name, value in pairs(change) do world.checker[name] = value end
		if prepare then prepare(world) end
		local cancels, on_cancel = Fixture.recorder()
		local successes, on_success = Fixture.recorder()
		helpers.assert_eq(world.build().check_requirements("m", on_success, on_cancel), true)
		failure = failure or { 1, "", "" }
		local answer = world.tasks[1].on_done(failure[1], failure[2], failure[3])
		helpers.assert_eq(cancels, { { "dependency_probe_failed" } })
		helpers.assert_eq({ #successes, #world.server_starts, #world.pulls }, { 0, 0, 0 })
		helpers.assert_eq(answer, true, "the cancellation was delivered")
		inspect(world)
	end)
end

--- A function answering one value.
--- @param value any
--- @return function
local function answers(value) return function() return value end end





-- ===================================
-- ===================================
-- ======= 1/ Before The Probe =======
-- ===================================
-- ===================================

helpers.describe("MLX import probe that cannot run", function()
	helpers.it("without a usable import statement nothing starts and the request ends with the reason logged", function()
		for reason, case in pairs({
			["checker is not loaded"] = { absent = true },
			["checker is not loaded "] = { probe = false },
			["statement missing"] = { probe = function() error("statement missing") end },
		}) do
			with_world(function(world)
				local cancels, on_cancel = Fixture.recorder()
				if case.absent then
					world.checker = nil
					package.preload["ai.engine.local_servers.mlx_deps_checker"] = function() error("no module") end
				else
					world.checker.import_probe = case.probe
				end
				local ok, manager = pcall(world.build)
				package.preload["ai.engine.local_servers.mlx_deps_checker"] = nil
				helpers.assert_true(ok, tostring(manager))
				helpers.assert_eq(manager.check_requirements("m", nil, on_cancel), true, reason)
				helpers.assert_eq(cancels, { { "import_probe_unavailable" } }, reason)
				helpers.assert_eq(#world.tasks, 0, reason)
				helpers.assert_true(world.logged("error", "import probe is unavailable", (reason:gsub("%s$", ""))), reason)
			end)
		end
	end)

	helpers.it("a runtime built for another processor is never started: it is flagged and its repair offered", function()
		local foreign = { path = "/venv/python3.12", archs = "x86_64" }
		for _, offer in ipairs({ true, false }) do
			with_world(function(world)
				local flagged, invalidate = Fixture.recorder()
				world.offer = offer
				world.checker.foreign_interpreter_cause = answers(foreign)
				world.checker.invalidate_runtime = invalidate
				local cancels, on_cancel = Fixture.recorder()
				helpers.assert_eq(world.build().check_requirements("m", nil, on_cancel), true)
				helpers.assert_eq(#world.tasks, 0)
				helpers.assert_eq(flagged, { { foreign } })
				helpers.assert_eq(world.offers, { foreign })
				helpers.assert_eq(cancels, { { "runtime_not_native" } })
				helpers.assert_true(world.logged("error", "/venv/python3.12", "x86_64"))
			end)
		end
	end)

	helpers.it("a foreign runtime is still offered for repair when flagging it fails or is not possible", function()
		for _, invalidate in ipairs({ false, function() error("read-only") end }) do
			with_world(function(world)
				world.checker.foreign_interpreter_cause = answers({ path = "p", archs = "a" })
				world.checker.invalidate_runtime = invalidate
				local cancels, on_cancel = Fixture.recorder()
				helpers.assert_eq(world.build().check_requirements("m", nil, on_cancel), true)
				helpers.assert_eq(#world.offers, 1)
				helpers.assert_eq(cancels, { { "runtime_not_native" } })
			end)
		end
	end)

	helpers.it("a native interpreter, or one whose processor is unknown, is probed", function()
		for _, reader in ipairs({ answers(nil), answers(false), "not a function" }) do
			with_world(function(world)
				world.checker.foreign_interpreter_cause = reader
				helpers.assert_eq(world.build().check_requirements("m"), true)
				helpers.assert_eq({ #world.tasks, #world.offers }, { 1, 0 })
			end)
		end
	end)
end)





-- ========================================
-- ========================================
-- ======= 2/ What The Failure Says =======
-- ========================================
-- ========================================

helpers.describe("MLX import probe failure without an importable installation", function()
	helpers.it("while the runtime installs, one notice asks to wait and no repair is offered", function()
		for _, notify_raises in ipairs({ false, true }) do
			fail_probe({ is_task_running = answers(true), runtime_installed = answers(false) }, function(world)
				helpers.assert_eq(world.notices, { { "mlx.deps_missing", "mlx.deps_missing_body", "info" } })
				helpers.assert_eq(#world.offers, 0)
				helpers.assert_true(world.logged("info", "while the selected runtime installs"))
				helpers.assert_eq(world.log_count("error"), 0)
			end, nil, function(world) world.notify_raises = notify_raises end)
		end
	end)

	helpers.it("an absent runtime offers its installation, never a repair", function()
		for _, broken in ipairs({ false, answers(false) }) do
			fail_probe({
				is_task_running = answers(false), runtime_installed = answers(false), is_runtime_broken = broken,
				has_failed = answers(true),
			}, function(world)
				helpers.assert_eq(world.offers, { { kind = "missing", repairable = true } })
				helpers.assert_eq(#world.notices, 0)
				helpers.assert_true(world.logged("warn", "runtime is not installed"))
			end)
		end
	end)

	helpers.it("a runtime already flagged broken offers the repair of the cause the checker holds", function()
		fail_probe({ runtime_installed = answers(false), is_runtime_broken = answers(true) }, function(world)
			helpers.assert_eq(world.offers, { "no cause" })
			helpers.assert_true(world.logged("warn", "again on the runtime flagged broken"))
			helpers.assert_eq(world.log_count("error"), 0)
		end)
	end)

	helpers.it("a failed installation offers its cause and is reset, so the next attempt runs again", function()
		local cause = { kind = "disk_full" }
		for _, runtime_installed in ipairs({ false, answers(true) }) do
			local resets, reset = Fixture.recorder()
			fail_probe({
				runtime_installed = runtime_installed, has_failed = answers(true),
				get_failure_cause = answers(cause), get_failure_message = answers("uv sync\nno space"),
				reset_bootstrap_state = reset,
			}, function(world)
				helpers.assert_eq(world.offers, { cause })
				helpers.assert_eq(#resets, 1)
				helpers.assert_true(world.logged("error", "definitively failed", "uv sync | no space"))
				helpers.assert_eq(world.log_count("error"), 1)
			end)
		end
	end)

	helpers.it("a failed installation is still offered when its details or its reset are missing", function()
		for _, reset in ipairs({ false, function() error("state locked") end }) do
			fail_probe({ has_failed = answers(true), reset_bootstrap_state = reset }, function(world)
				helpers.assert_eq(world.offers, { "no cause" })
				helpers.assert_true(world.logged("error", "definitively failed"))
			end)
		end
	end)
end)

helpers.describe("MLX import probe failure of an installed runtime", function()
	helpers.it("an installed runtime that does not import is flagged broken with the cause its output names", function()
		for _, has_failed in ipairs({ false, answers(false) }) do
			local flagged, invalidate = Fixture.recorder()
			fail_probe({ has_failed = has_failed, invalidate_runtime = invalidate }, function(world)
				helpers.assert_eq(#world.offers, 1)
				local cause = world.offers[1]
				helpers.assert_eq({ cause.kind, cause.path, cause.exit_code }, { "permission", "/venv/mlx.so", 126 })
				helpers.assert_true(flagged[1][1] == cause, "the flag and the offer name one cause")
				helpers.assert_eq(#flagged, 1)
				helpers.assert_true(world.logged("error", PYTHON, "exit=126", "cause=permission", "path=/venv/mlx.so",
					"loading mlx | /venv/mlx.so: Permission denied"))
				helpers.assert_eq(#world.notices, 0)
			end, { 126, "loading mlx", "/venv/mlx.so: Permission denied" })
		end
	end)

	helpers.it("a silent failure of the import is an import failure the repair can fix", function()
		for _, invalidate in ipairs({ false, function() error("read-only") end }) do
			fail_probe({ invalidate_runtime = invalidate }, function(world)
				helpers.assert_eq(world.offers, { { kind = "import_failed", exit_code = 3, repairable = true } })
				helpers.assert_true(world.logged("error", "exit=3", "cause=import_failed", "(no output)"))
			end, { 3, "", nil })
		end
	end)

	helpers.it("a failure that printed one line keeps that line in the report", function()
		fail_probe({}, function(world)
			helpers.assert_true(world.logged("error", "exit=2", "ImportError: libmlx"))
			helpers.assert_true(not world.logged("error", "(no output)"))
		end, { 2, "ImportError: libmlx", "" })
	end)

	helpers.it("an offer that cannot be shown is reported, and the request still ends", function()
		for _, offer in ipairs({ false, function() error("no dialog") end }) do
			fail_probe({}, function(world)
				helpers.assert_true(world.logged("error", "could not be scheduled",
					offer and "no dialog" or "false"))
			end, nil, function(world) world.offer = offer end)
		end
		fail_probe({}, function(world)
			helpers.assert_true(not world.logged("error", "could not be scheduled"))
		end)
	end)

	helpers.it("tells nothing to a caller that went away while the probe ran", function()
		with_world(function(world)
			local current = true
			local cancels, on_cancel = Fixture.recorder()
			world.build().check_requirements("m", nil, on_cancel, { is_current = function() return current end })
			current = false
			world.tasks[1].on_done(1, "", "ImportError")
			helpers.assert_eq(cancels, { { "stale" } })
			helpers.assert_eq({ #world.offers, #world.notices, world.log_count("error") }, { 0, 0, 0 })
		end)
	end)
end)
