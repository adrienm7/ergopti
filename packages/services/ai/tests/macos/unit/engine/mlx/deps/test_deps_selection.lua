--- tests/unit/ai/engine/mlx/deps/test_deps_selection.lua

--- ==============================================================================
--- MODULE: MLX Selection Tests
--- DESCRIPTION:
--- Selecting the MLX backend is the only authority that installs, rebuilds or
--- retries the runtime. It is spent once, joins what is already running, and a
--- button of an older failure is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.mlx_launch_fixture")
local scenario = Fixture.scenario

local FINGERPRINT = Fixture.VENV .. "/.last_sync_hash"
local IMPORT_CAUSE = Fixture.IMPORT_CAUSE
local with_remove, removed = Fixture.with_remove, Fixture.removed
local fail_install = Fixture.fail_install

--- Whether the last launch asked the script to rebuild.
local function repaired(world)
	return world.tasks[#world.tasks].args[2]:find("ERGOPTI_MLX_REPAIR=1", 1, true) ~= nil
end





-- ====================================
-- ====================================
-- ======= 1/ Authority ===============
-- ====================================
-- ====================================

helpers.describe("MLX selection of an installed or broken runtime", function()
	helpers.it("reuses an installed runtime without a process", scenario({ installed = true }, function(world)
		helpers.assert_eq(world.select(), true)
		helpers.assert_eq(world.results, { true })
		helpers.assert_eq(#world.tasks, 0)
		helpers.assert_eq(world.logged("info")[1], "MLX backend selected; bootstrap authorized if the runtime is absent.")
	end))

	helpers.it("rebuilds an installed runtime when asked to repair", scenario({ installed = true }, function(world)
		world.files[Fixture.VENV] = "directory"
		helpers.assert_true(world.select())
		helpers.assert_true(world.checker.is_ready())
		world.results = {}
		helpers.assert_eq(world.select({ repair = true }), true)
		helpers.assert_eq(world.results, {}, "the rebuild is not finished")
		helpers.assert_eq(#world.tasks, 1)
		helpers.assert_true(repaired(world))
		local info = world.logged("info")
		local announced = false
		for _, line in ipairs(info) do
			announced = announced or line == "MLX repair requested; the runtime is removed and rebuilt."
		end
		helpers.assert_true(announced)
	end))

	helpers.it("rebuilds a broken runtime without being asked", scenario({ installed = true }, function(world)
		world.files[Fixture.VENV] = "directory"
		with_remove(removed, function() world.checker.invalidate_runtime(IMPORT_CAUSE) end)
		helpers.assert_true(world.select())
		helpers.assert_true(repaired(world))
		helpers.assert_true(world.checker.is_pending())
		helpers.assert_nil(world.checker.get_failure_message(), "the retry clears the old explanation")
		helpers.assert_eq(world.checker.get_failure_cause().line, IMPORT_CAUSE.line,
			"the probe's proof stays readable until the rebuild ends")
	end))

	for _, opts in ipairs({ { repair = "yes" }, { repair = false }, "repair" }) do
		helpers.it("does not take " .. (type(opts) == "table" and "repair=" .. tostring(opts.repair) or "a string")
			.. " for a repair", scenario({ installed = true }, function(world)
				helpers.assert_eq(world.select(opts), true)
				helpers.assert_eq(#world.tasks, 0)
			end))
	end

	helpers.it("spends its grant on one check only", scenario({ installed = true }, function(world)
		helpers.assert_true(world.select())
		world.files[FINGERPRINT] = nil
		helpers.assert_true(world.checker.check_and_install_deps())
		helpers.assert_eq(#world.tasks, 0, "a later check never installs without a selection")
		helpers.assert_true(world.checker.is_missing())
	end))
end)

helpers.describe("MLX selection beside another install", function()
	helpers.it("joins a running install without leaving a grant behind", scenario(nil, function(world)
		helpers.assert_true(world.select())
		helpers.assert_eq(world.select({ repair = true }), true)
		helpers.assert_eq(#world.tasks, 1)
		helpers.assert_true(world.checker.is_pending(), "the running install keeps its state")
		world.tasks[1].finish(1)
		helpers.assert_eq(world.results, { false, false })
		helpers.assert_true(world.checker.reset_bootstrap_state())
		helpers.assert_true(world.checker.check_and_install_deps())
		helpers.assert_eq(#world.tasks, 1)
		helpers.assert_true(world.checker.is_missing())
	end))

	helpers.it("answers the known failure while the timed-out process is still stopping", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.timers[1]:fire()
		world.results = {}
		helpers.assert_eq(world.select(), true)
		helpers.assert_eq(world.results, { false }, "a second install must not start beside the first one")
		helpers.assert_true(world.checker.has_failed())
		helpers.assert_eq(#world.tasks, 1)
	end))

	helpers.it("keeps a caller waiting when its runtime broke before the answer", scenario(nil, function(world)
		local late = {}
		helpers.assert_true(world.select())
		world.tasks[1].emit("VENV_SYNC_RAN\n")
		helpers.assert_true(world.checker.install_for_selection(function(ok) late[#late + 1] = ok end))
		world.on.callback = function() world.on.callback = nil; world.pause() end
		world.tasks[1].finish(0, "VENV_SYNC_RAN\n")
		with_remove(removed, function() world.checker.invalidate_runtime(IMPORT_CAUSE) end)
		world.publish_pause()
		helpers.assert_true(world.resume())
		world.timers[#world.timers]:fire()
		helpers.assert_eq(late, {}, "a broken runtime is not announced as ready")
		helpers.assert_true(world.select())
		world.tasks[2].finish(0)
		helpers.assert_eq(late, { true }, "the rebuild answers the caller that was still waiting")
	end))
end)





-- ====================================
-- ====================================
-- ======= 2/ Retry ===================
-- ====================================
-- ====================================

helpers.describe("MLX selection refused or retried after a failure", function()
	helpers.it("retries a failure from the dialog that shows it", scenario(nil, function(world)
		fail_install(world)
		local revision = world.checker.get_failure_cause().failure_revision
		helpers.assert_eq(world.select({ failure_revision = revision }), true)
		helpers.assert_eq(#world.tasks, 2)
	end))

	helpers.it("refuses a dialog opened for an older failure", scenario(nil, function(world)
		fail_install(world)
		local revision = world.checker.get_failure_cause().failure_revision
		fail_install(world)
		world.results = {}
		helpers.assert_eq(world.select({ failure_revision = revision }), false)
		helpers.assert_eq(#world.tasks, 2)
		helpers.assert_eq(world.results, {}, "a refused button is no install result")
		helpers.assert_true(world.traced("debug",
			"MLX failure retry refused: its modal receipt is stale or its native owner is unavailable."))
		helpers.assert_true(world.checker.has_failed())
	end))

	helpers.it("refuses a dialog whose failure is replaced while the retry is announced", scenario(nil, function(world)
		fail_install(world)
		local revision = world.checker.get_failure_cause().failure_revision
		-- Second admission read: the first one admitted the dialog.
		local reads = 0
		world.on.admission = function()
			reads = reads + 1
			if reads == 2 then world.checker.reset_bootstrap_state() end
		end
		helpers.assert_eq(world.select({ failure_revision = revision }), false)
		helpers.assert_eq(#world.tasks, 1)
	end))

	helpers.it("changes nothing while admission is closed, and keeps no grant", scenario(nil, function(world)
		world.transition = true
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(world.results, {})
		world.transition = false
		helpers.assert_true(world.checker.check_and_install_deps())
		helpers.assert_eq(#world.tasks, 0, "the refused selection cannot authorize a later check")
		helpers.assert_true(world.checker.is_missing())
	end))
end)
