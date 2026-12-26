--- tests/unit/ai/engine/mlx/deps/test_deps_checker_failure_report.lua

--- ==============================================================================
--- MODULE: MLX Dependency Checker Failure Report
--- DESCRIPTION:
--- Ends the real bootstrap with a failure and states what is logged and what a
--- caller can explain: the retained output, the platform the diagnosis was
--- given, and the revision that identifies each published failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.mlx_deps_world_fixture")

local DETECTOR = "ai.engine.api.backend_detector"
-- uv prints this on an unsupported Mac, and on a supported one handed a Python
-- built for another platform: only the platform probe can tell them apart.
local NO_WHEEL = "error: mlx has no wheel for the current platform"

--- Fails a bootstrap that printed one line and returns the published cause.
--- @param world table
--- @param checker table
--- @param line string
--- @return table cause
local function fail_with(world, checker, line)
	local task = World.start(world, checker)
	task.emit(line .. "\n", "")
	task.finish(1)
	helpers.assert_eq(checker.get_state(), "failed")
	return checker.get_failure_cause()
end





-- ==================================
-- ==================================
-- ======= 1/ Retained Output =======
-- ==================================
-- ==================================

helpers.describe("The record of a failed MLX bootstrap", function()
	helpers.it("joins every retained line, oldest first", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		task.emit("VENV_SYNC_RAN\nfirst\nDEPS_SYNCING\nsecond\n", "")
		world.clear()
		task.finish(3)
		helpers.assert_eq(world.logged("error"),
			{ "MLX bootstrap failed (exit=3, cause=exit, path=nil). Last output: first | second" })
	end))

	helpers.it("says so when the script printed nothing", World.scoped(function(world, checker)
		World.start(world, checker).finish(1)
		helpers.assert_eq(world.logged("error"),
			{ "MLX bootstrap failed (exit=1, cause=exit, path=nil). Last output: (no output)" })
	end))

	helpers.it("carries the timeout status when the script never ends", World.scoped(function(world, checker)
		World.start(world, checker)
		world.running(1800)[1].fire()
		helpers.assert_eq({ checker.get_state(), checker.get_failure_cause().exit_code }, { "failed", 124 })
	end))

	for _, marker in ipairs({
		"VENV_SYNC_RAN", "UV_INSTALLING", "UV_INSTALLED", "PYTHON_INSTALLING", "PYTHON_INSTALLED", "VENV_CREATING",
		"VENV_CREATED", "DEPS_SYNCING", "DEPS_SYNCED", "VENV_REMOVING", "IMPORT_CHECKING",
	}) do
		helpers.it("never quotes the marker " .. marker .. " as the cause", World.scoped(function(world, checker)
			helpers.assert_nil(fail_with(world, checker, marker).line)
		end))
	end
end)





-- ===================================
-- ===================================
-- ======= 2/ Platform Context =======
-- ===================================
-- ===================================

helpers.describe("The platform an MLX failure is read against", function()
	helpers.it("blames the Python on a Mac that supports MLX", World.scoped(function(world, checker)
		package.loaded[DETECTOR] = {
			mlx_support = function() return true, { arch = "arm64", macos_major = 15 } end,
		}
		local cause = fail_with(world, checker, NO_WHEEL)
		helpers.assert_eq(cause.kind, "python")
		helpers.assert_eq(cause.machine, "mlx.machine_apple_silicon, macOS 15")
	end))

	helpers.it("names the Mac that cannot run MLX", World.scoped(function(world, checker)
		package.loaded[DETECTOR] = {
			mlx_support = function() return false, { arch = "x86_64", macos_major = 13 } end,
		}
		local cause = fail_with(world, checker, NO_WHEEL)
		helpers.assert_eq(cause.kind, "unsupported")
		helpers.assert_eq(cause.machine, "mlx.machine_intel, macOS 13")
	end))

	helpers.it("keeps the verdict of a probe that describes no machine", World.scoped(function(world, checker)
		package.loaded[DETECTOR] = { mlx_support = function() return true, nil end }
		local cause = fail_with(world, checker, NO_WHEEL)
		helpers.assert_eq(cause.kind, "python")
		helpers.assert_eq(cause.machine, "")
	end))

	helpers.it("logs a probe that failed and claims nothing about the Mac", World.scoped(function(world, checker)
		package.loaded[DETECTOR] = { mlx_support = function() error("sw_vers refused", 0) end }
		local cause = fail_with(world, checker, NO_WHEEL)
		helpers.assert_eq(cause.kind, "unsupported")
		helpers.assert_nil(cause.machine)
		helpers.assert_eq(world.logged("error")[1], "The MLX platform probe failed: sw_vers refused.")
	end))

	helpers.it("logs a detector that offers no probe", World.scoped(function(world, checker)
		for _, detector in ipairs({ true, { mlx_support = true } }) do
			package.loaded[DETECTOR] = detector
			local cause = fail_with(world, checker, NO_WHEEL)
			helpers.assert_eq(cause.kind, "unsupported")
			helpers.assert_nil(cause.machine)
			helpers.assert_eq(world.logged("error")[1],
				"The MLX platform probe is unavailable: " .. tostring(detector) .. ".")
		end
	end))

	helpers.it("does not lose a proven network refusal to a missing probe", World.scoped(function(world, checker)
		package.loaded["core.fs.adapters.file_system"] = {
			read = function(path)
				local handle = assert(io.open(path, "rb"))
				local text = handle:read("*a")
				handle:close()
				return text
			end,
		}
		for _, detector in ipairs({ { mlx_support = true }, { mlx_support = function() error("refused") end } }) do
			package.loaded[DETECTOR] = detector
			local verdicts = {}
			local task = World.start(world, checker, function(ok) verdicts[#verdicts + 1] = ok end)
			task.emit("", "__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:unavailable\n")
			task.finish(78)
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(checker.get_failure_cause().kind, "proxy")
		end
	end))

	helpers.it("logs a detector that cannot be loaded", World.scoped(function(world, checker)
		package.preload[DETECTOR] = function() error("detector unreadable", 0) end
		package.loaded[DETECTOR] = nil
		local ok, cause = pcall(fail_with, world, checker, NO_WHEEL)
		package.preload[DETECTOR] = nil
		helpers.assert_true(ok, tostring(cause))
		helpers.assert_eq(cause.kind, "unsupported")
		helpers.assert_contains(world.logged("error")[1], "The MLX platform probe is unavailable: ")
		helpers.assert_contains(world.logged("error")[1], "detector unreadable")
	end))
end)





-- ====================================
-- ====================================
-- ======= 3/ Published Failure =======
-- ====================================
-- ====================================

helpers.describe("A published MLX failure", function()
	helpers.it("explains the cause, the venv a repair replaces and today's log", World.scoped(function(world, checker)
		fail_with(world, checker, "ImportError: broken wheel")
		helpers.assert_eq(checker.get_failure_message(), table.concat({
			"mlx.cause_import\nmlx.repair_detail(ImportError: broken wheel)",
			"mlx.repair_action(" .. World.VENV .. "; mlx.repair_button)",
			"mlx.repair_log(" .. package.loaded["core.logger.engine.logger"].today_log_path() .. ")",
		}, "\n\n"))
	end))

	helpers.it("takes the next revision, and its retry another", World.scoped(function(world, checker)
		helpers.assert_eq(fail_with(world, checker, "a").failure_revision, 1)
		helpers.assert_eq(fail_with(world, checker, "b").failure_revision, 3)
	end))
end)
