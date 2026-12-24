--- tests/unit/ai/engine/mlx/deps/test_deps_runtime_state.lua

--- ==============================================================================
--- MODULE: MLX Runtime State Tests
--- DESCRIPTION:
--- The public state of the MLX runtime: its accessors, the revision that ties a
--- dialog's button to the failure it was opened for, the broken flag set by a
--- failed import probe and the reset of a failed install.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.mlx_launch_fixture")
local scenario = Fixture.scenario

local FINGERPRINT = Fixture.VENV .. "/.last_sync_hash"
local IMPORT_CAUSE = Fixture.IMPORT_CAUSE
local with_remove, removed = Fixture.with_remove, Fixture.removed
local fail_install = Fixture.fail_install

--- Reads the four state predicates at once.
local function predicates(checker)
	return {
		state = checker.get_state(), ready = checker.is_ready(), pending = checker.is_pending(),
		failed = checker.has_failed(), missing = checker.is_missing(),
	}
end





-- ====================================
-- ====================================
-- ======= 1/ State ===================
-- ====================================
-- ====================================

helpers.describe("MLX runtime state", function()
	helpers.it("names exactly one state at each step", scenario(nil, function(world)
		local checker = world.checker
		helpers.assert_eq(predicates(checker),
			{ state = "pending", ready = false, pending = true, failed = false, missing = false })
		helpers.assert_nil(checker.get_failure_cause())

		helpers.assert_true(checker.check_and_install_deps())
		helpers.assert_eq(predicates(checker),
			{ state = "missing", ready = false, pending = false, failed = false, missing = true })
		helpers.assert_eq(#world.tasks, 0, "a check is not a selection")

		fail_install(world)
		helpers.assert_eq(predicates(checker),
			{ state = "failed", ready = false, pending = false, failed = true, missing = false })

		helpers.assert_true(world.select())
		helpers.assert_eq(checker.is_task_running(), true)
		world.tasks[2].finish(0)
		helpers.assert_eq(checker.is_task_running(), false)
		helpers.assert_eq(predicates(checker),
			{ state = "ready", ready = true, pending = false, failed = false, missing = false })
	end))

	helpers.it("hands out copies of the cause, never the retained one", scenario(nil, function(world)
		fail_install(world)
		local copy = world.checker.get_failure_cause()
		helpers.assert_eq(copy.kind, "exit")
		copy.kind = "tampered"
		helpers.assert_eq(world.checker.get_failure_cause().kind, "exit")
	end))
end)





-- ====================================
-- ====================================
-- ======= 2/ Failure Revision ========
-- ====================================
-- ====================================

helpers.describe("MLX failure revision admission", function()
	helpers.it("admits only the current, whole and positive revision", scenario(nil, function(world)
		local admitted = world.checker.failure_action_admitted
		helpers.assert_eq(admitted(0), false, "nothing failed yet")
		fail_install(world)
		local revision = world.checker.get_failure_cause().failure_revision
		helpers.assert_eq(admitted(revision), true)
		for _, wrong in ipairs({ revision + 1, revision - 1, revision + 0.5, -revision, 0, math.huge, 0 / 0,
			tostring(revision), true, {} }) do
			helpers.assert_eq(admitted(wrong), false, "not the current receipt: " .. tostring(wrong))
		end
		helpers.assert_eq(admitted(nil), false)
	end))

	helpers.it("refuses while the runtime is being installed or admission is closed", scenario(nil, function(world)
		fail_install(world)
		local revision = world.checker.get_failure_cause().failure_revision
		world.transition = true
		helpers.assert_eq(world.checker.failure_action_admitted(revision), false)
		world.transition = false
		helpers.assert_eq(world.checker.failure_action_admitted(revision), true)

		-- A timed-out install keeps its process until the real exit.
		helpers.assert_true(world.select())
		world.timers[#world.timers]:fire()
		local timed_out = world.checker.get_failure_cause().failure_revision
		helpers.assert_true(world.checker.is_task_running())
		helpers.assert_eq(world.checker.failure_action_admitted(timed_out), false)
		world.tasks[2].finish(143)
		helpers.assert_eq(world.checker.failure_action_admitted(timed_out), true)
	end))

	helpers.it("refuses a revision whose failure was replaced while admission was read", scenario(nil, function(world)
		fail_install(world)
		local revision = world.checker.get_failure_cause().failure_revision
		world.on.admission = function()
			world.on.admission = nil
			with_remove(removed, function() world.checker.invalidate_runtime(IMPORT_CAUSE) end)
		end
		helpers.assert_eq(world.checker.failure_action_admitted(revision), false)
	end))

	helpers.it("refuses when an install started while admission was read", scenario(nil, function(world)
		with_remove(removed, function() world.checker.invalidate_runtime(nil) end)
		fail_install(world)
		local revision = world.checker.get_failure_cause().failure_revision
		world.on.admission = function()
			world.on.admission = nil
			helpers.assert_true(world.select())
		end
		helpers.assert_eq(world.checker.failure_action_admitted(revision), false)
	end))
end)

helpers.describe("MLX failure revision numbering", function()
	helpers.it("grows with every published, cleared or retried failure", scenario(nil, function(world)
		local checker = world.checker
		fail_install(world)
		local first = checker.get_failure_cause().failure_revision
		fail_install(world)
		local second = checker.get_failure_cause().failure_revision
		helpers.assert_eq(second, first + 2, "the retry cleared the first failure, then failed again")

		helpers.assert_true(checker.reset_bootstrap_state())
		fail_install(world)
		local third = checker.get_failure_cause().failure_revision
		helpers.assert_eq(third, second + 2, "the reset cleared the second failure")

		helpers.assert_true(world.select())
		world.tasks[#world.tasks].finish(0)
		with_remove(removed, function() checker.invalidate_runtime(IMPORT_CAUSE) end)
		helpers.assert_eq(checker.get_failure_cause().failure_revision, third + 3,
			"the retry, the success and the failed probe each end the previous receipt")
		with_remove(removed, function() checker.invalidate_runtime(nil) end)
		helpers.assert_eq(checker.get_failure_cause().failure_revision, third + 4)
	end))

	helpers.it("stays unused by a cleared failure", scenario(nil, function(world)
		fail_install(world)
		helpers.assert_true(world.checker.reset_bootstrap_state())
		-- The current number, but no failure to act on.
		helpers.assert_eq(world.checker.failure_action_admitted(2), false)
	end))
end)





-- ====================================
-- ====================================
-- ======= 3/ Broken Runtime ==========
-- ====================================
-- ====================================

helpers.describe("MLX runtime invalidation", function()
	helpers.it("publishes the probe's cause and removes the fingerprint", scenario({ installed = true }, function(world)
		local checker = world.checker
		helpers.assert_true((checker.runtime_installed()))
		helpers.assert_eq(checker.is_runtime_broken(), false)
		local paths = with_remove(removed, function()
			helpers.assert_eq(checker.invalidate_runtime(IMPORT_CAUSE), true)
		end)
		helpers.assert_eq(paths, { FINGERPRINT })
		helpers.assert_eq(checker.is_runtime_broken(), true)
		helpers.assert_eq((checker.runtime_installed()), false)
		helpers.assert_true(checker.is_missing())
		local cause = checker.get_failure_cause()
		helpers.assert_eq(cause.kind, "import_failed")
		helpers.assert_eq(cause.line, IMPORT_CAUSE.line)
		helpers.assert_true(checker.get_failure_message():find("No module named mlx_lm", 1, true) ~= nil)
		helpers.assert_eq(world.logged("error"), {}, "a removed fingerprint is not an error")
		helpers.assert_eq(world.logged("warn"),
			{ "MLX runtime invalidated; the next MLX selection repairs " .. Fixture.VENV .. "." })
	end))

	helpers.it("still names a broken runtime when the probe gave no cause", scenario(nil, function(world)
		fail_install(world)
		with_remove(removed, function() helpers.assert_true(world.checker.invalidate_runtime("no cause")) end)
		local cause = world.checker.get_failure_cause()
		helpers.assert_eq(cause.kind, "import_failed", "the earlier failure is not reported in its place")
		helpers.assert_eq(cause.repairable, true)
		helpers.assert_eq(world.checker.get_failure_message(), "mlx.runtime_broken_body")
	end))

	for _, row in ipairs({
		{ label = "refused", remove = function() return nil, "Permission denied" end, detail = "Permission denied" },
		{ label = "raised", remove = function() error("sandbox", 0) end, detail = "sandbox" },
	}) do
		helpers.it("stays broken when removing the fingerprint is " .. row.label, scenario({ installed = true }, function(world)
			with_remove(row.remove, function() helpers.assert_eq(world.checker.invalidate_runtime(IMPORT_CAUSE), true) end)
			helpers.assert_eq((world.checker.runtime_installed()), false)
			helpers.assert_eq(world.logged("error"), { "MLX runtime flagged broken, but its fingerprint "
				.. FINGERPRINT .. " was not removed: " .. row.detail })
		end))
	end

	helpers.it("leaves a running install alone", scenario(nil, function(world)
		helpers.assert_true(world.select())
		local paths = with_remove(removed, function()
			helpers.assert_eq(world.checker.invalidate_runtime(IMPORT_CAUSE), false)
		end)
		helpers.assert_eq(paths, {})
		helpers.assert_eq(world.checker.is_runtime_broken(), false)
		helpers.assert_true(world.checker.is_pending())
		helpers.assert_true(world.traced("debug", "MLX runtime invalidation skipped: its bootstrap is running."))
	end))

	helpers.it("removes nothing when the runtime's folder cannot be named", scenario({ installed = true }, function(world)
		local getenv = os.getenv
		os.getenv = function(name) if name == "HOME" then return nil end; return getenv(name) end
		local paths = with_remove(removed, function()
			local ok, err = xpcall(function()
				helpers.assert_eq(world.checker.invalidate_runtime(IMPORT_CAUSE), false)
			end, debug.traceback)
			os.getenv = getenv
			if not ok then error(err, 0) end
		end)
		helpers.assert_eq(paths, {})
		helpers.assert_eq(world.checker.is_runtime_broken(), false)
		helpers.assert_eq(world.logged("error"),
			{ "Cannot invalidate the MLX runtime: its folder cannot be named." })
	end))
end)





-- ====================================
-- ====================================
-- ======= 4/ Reset ===================
-- ====================================
-- ====================================

helpers.describe("MLX failed state reset", function()
	helpers.it("clears a failure and everything that explained it", scenario(nil, function(world)
		fail_install(world)
		helpers.assert_eq(world.checker.reset_bootstrap_state(), true)
		helpers.assert_true(world.traced("info",
			"Resetting MLX bootstrap state from 'failed' back to 'pending' — retry now possible."))
		helpers.assert_true(world.checker.is_pending())
		helpers.assert_nil(world.checker.get_failure_message())
		helpers.assert_nil(world.checker.get_failure_cause())
		helpers.assert_eq(world.checker.reset_bootstrap_state(), false, "there is nothing left to reset")
	end))

	helpers.it("keeps the failure while admission is closed", scenario(nil, function(world)
		fail_install(world)
		world.transition = true
		helpers.assert_eq(world.checker.reset_bootstrap_state(), false)
		helpers.assert_true(world.checker.has_failed())
		helpers.assert_true(world.traced("debug", "reset_bootstrap_state(): rejected by pause admission."))
	end))

	helpers.it("keeps the failure while the timed-out process is still running", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.timers[1]:fire()
		helpers.assert_true(world.checker.has_failed())
		helpers.assert_eq(world.checker.reset_bootstrap_state(), false)
		helpers.assert_true(world.checker.has_failed())
		helpers.assert_not_nil(world.checker.get_failure_cause())
		helpers.assert_true(world.traced("debug",
			"reset_bootstrap_state(): a bootstrap task is already running — ignoring."))
		world.tasks[1].finish(143)
		helpers.assert_eq(world.checker.reset_bootstrap_state(), true)
	end))

	helpers.it("leaves a missing or ready runtime as it is", scenario({ installed = true }, function(world)
		helpers.assert_true(world.select())
		helpers.assert_eq(world.checker.reset_bootstrap_state(), false)
		helpers.assert_true(world.checker.is_ready())
		with_remove(removed, function() world.checker.invalidate_runtime(IMPORT_CAUSE) end)
		helpers.assert_eq(world.checker.reset_bootstrap_state(), false)
		helpers.assert_true(world.checker.is_missing())
	end))
end)
