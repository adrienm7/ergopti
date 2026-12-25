--- tests/unit/ai/engine/mlx/deps/test_deps_launch_command.lua

--- ==============================================================================
--- MODULE: MLX Bootstrap Launch Preparation Tests
--- DESCRIPTION:
--- What the MLX dependency checker hands to the native layer before a process
--- exists: the exact command of each transport, the ports it asks, and how
--- each refusal is published while nothing was started.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.mlx_launch_fixture")
local scenario = Fixture.scenario

local PYTHON = helpers.HEALTHY_PYTHON
local QUOTED_ROOT = "'/Volumes/It'\\''s mine/driver'"
local QUOTED_SCRIPT = "'/Volumes/It'\\''s mine/driver/ai/engine/ensure-mlx-deps.sh'"
local ENVIRONMENT = "PROJECT_ROOT=" .. QUOTED_ROOT
	.. " ERGOPTI_NATIVE_ARCH='arm64' ERGOPTI_NATIVE_PYTHONS='" .. PYTHON .. ":" .. Fixture.HOMEBREW_PYTHON .. "' "

--- Quotes the way a POSIX shell reads back, written here on purpose: the
--- expected command must not come from the helper the module uses.
local function quoted(text)
	return "'" .. text:gsub("'", "'\\''") .. "'"
end

--- The launch line of the Python transport for one installer command.
local function python_launch(command)
	return "( " .. Fixture.PRELUDE .. ": ); "
		.. "_ergopti_bootstrap_network_status=$?; "
		.. "[ \"$_ergopti_bootstrap_network_status\" -eq 0 ] || exit \"$_ergopti_bootstrap_network_status\"; "
		.. "exec '" .. PYTHON .. "' -u '" .. Fixture.WRAPPER .. "' /bin/bash -c " .. quoted(command)
end

--- Asserts that nothing native was started and the caller was told once.
local function assert_refused(world)
	helpers.assert_eq(#world.tasks, 0, "a refused preparation starts no process")
	helpers.assert_eq(world.results, { false }, "the caller is answered once")
	helpers.assert_true(world.checker.has_failed())
	helpers.assert_eq(world.checker.is_task_running(), false)
end





-- ====================================
-- ====================================
-- ======= 1/ Python Transport ========
-- ====================================
-- ====================================

helpers.describe("MLX launch through the Mac's native Python", function()
	helpers.it("hands bash the admitted, fully quoted installer command", scenario(nil, function(world)
		helpers.assert_true(world.select())
		helpers.assert_eq(#world.tasks, 1)
		local task = world.tasks[1]
		helpers.assert_eq(task.executable, "/bin/bash")
		local command = "ERGOPTI_BOOTSTRAP_PYTHON='" .. PYTHON .. "' " .. ENVIRONMENT .. "/bin/bash " .. QUOTED_SCRIPT
		helpers.assert_eq(task.args, { "-c", python_launch(command) })
		helpers.assert_eq(world.preludes, { { tag = "MLX-DEPS", python = PYTHON } },
			"the route is admitted for the interpreter that will use it")
		helpers.assert_eq(world.journal, { "wrapper.create:MLX dependency", "task.start" })
		helpers.assert_eq(#world.native_calls, 0, "a Mac with a native Python never takes the native transport")
		helpers.assert_eq(world.results, {}, "a launch is not a result")
		helpers.assert_true(world.checker.is_task_running())
		helpers.assert_true(world.checker.is_pending())
	end))

	helpers.it("traces the launch it may have to be diagnosed from", scenario(nil, function(world)
		helpers.assert_true(world.select())
		local command = ENVIRONMENT .. "/bin/bash " .. QUOTED_SCRIPT
		for _, text in ipairs({
			"Executing dependency validation script in background (root=" .. Fixture.ROOT .. ")…",
			"Full bash command: " .. command,
			"PTY wrapper created successfully at " .. Fixture.WRAPPER,
			"Creating hs.task for PTY wrapper execution…",
			"hs.task created successfully", "Starting hs.task…", "hs.task started successfully",
		}) do
			helpers.assert_true(world.traced("debug", text), "missing trace: " .. text)
		end
	end))

	helpers.it("adds the repair flag only when the user asked for a repair", scenario(nil, function(world)
		world.files[Fixture.VENV] = "directory"
		helpers.assert_true(world.select({ repair = true }))
		local command = "ERGOPTI_BOOTSTRAP_PYTHON='" .. PYTHON .. "' " .. ENVIRONMENT
			.. "ERGOPTI_MLX_REPAIR=1 /bin/bash " .. QUOTED_SCRIPT
		helpers.assert_eq(world.tasks[1].args[2], python_launch(command))
		helpers.assert_true(world.traced("info",
			"Repairing the MLX runtime: " .. Fixture.VENV .. " is removed, then rebuilt."))
	end))

	helpers.it("leaves a linked venv to the script when nothing is to be removed", scenario(nil, function(world)
		world.links[Fixture.VENV] = "link"
		helpers.assert_true(world.select())
		helpers.assert_eq(#world.tasks, 1, "only a repair deletes the folder, so only a repair needs its owner")
	end))

	helpers.it("names a repair refused on a link and removes nothing", scenario(nil, function(world)
		world.links[Fixture.VENV] = "link"
		helpers.assert_eq(world.select({ repair = true }), false)
		assert_refused(world)
		local cause = world.checker.get_failure_cause()
		helpers.assert_eq(cause.kind, "foreign_path")
		helpers.assert_eq(cause.path, Fixture.VENV)
		helpers.assert_eq(cause.line, "symbolic link")
		helpers.assert_eq(cause.repairable, false, "the button that would delete a foreign folder is not offered")
		local errors = world.logged("error")
		helpers.assert_eq(#errors, 1)
		helpers.assert_eq(errors[1]:find("MLX repair refused: " .. Fixture.VENV .. " is not ", 1, true), 1)
		helpers.assert_eq(errors[1]:match("%(.-%)%.$"), "(symbolic link).")
	end))
end)

helpers.describe("MLX launch refused before a process exists", function()
	for _, script in ipairs({ "/Volumes/moved/ensure-mlx-deps.sh", "/ai/engine/ensure-mlx-deps.sh" }) do
		helpers.it("refuses a script whose driver root cannot be named: " .. script,
			scenario({ script = script }, function(world)
				helpers.assert_eq(world.select(), false)
				assert_refused(world)
				helpers.assert_eq(world.checker.get_failure_message(), "Chemin du script MLX invalide.")
				helpers.assert_eq(world.journal, { "callback:false" }, "no port is asked for an unusable script")
				helpers.assert_eq(#world.logged("error"), 1)
			end))
	end

	for label, prelude in pairs({ absent = false, empty = "" }) do
		helpers.it("stops before the wrapper when the network admission is " .. label, scenario(nil, function(world)
			world.prelude = prelude or nil
			helpers.assert_eq(world.select(), false)
			assert_refused(world)
			helpers.assert_eq(world.checker.get_failure_message(), "mlx.deps_failed")
			helpers.assert_eq(world.count("wrapper.create"), 0)
			helpers.assert_eq(world.logged("error"),
				{ "MLX network admission could not be prepared: route refused." })
		end))
	end

	helpers.it("names a wrapper that could not be written", scenario(nil, function(world)
		world.wrapper = nil
		helpers.assert_eq(world.select(), false)
		assert_refused(world)
		helpers.assert_eq(world.checker.get_failure_message(), "mlx.deps_pty_write_failed")
		helpers.assert_eq(world.logged("error"),
			{ "Failed to publish the MLX process-group wrapper: disk refused." })
	end))

	helpers.it("removes the wrapper of a task the system refused to create", scenario(nil, function(world)
		world.refuse_task = true
		helpers.assert_eq(world.select(), false)
		assert_refused(world)
		helpers.assert_eq(world.checker.get_failure_message(), "mlx.deps_task_create_failed")
		helpers.assert_eq(world.journal, { "wrapper.create:MLX dependency",
			"wrapper.remove:" .. Fixture.WRAPPER, "callback:false" })
		helpers.assert_eq(world.logged("error"), { "MLX dependency bootstrap task creation returned nil." })
	end))
end)





-- ====================================
-- ====================================
-- ======= 2/ Native Transport ========
-- ====================================
-- ====================================

helpers.describe("MLX launch without a native Python", function()
	helpers.it("prepares the launcher's own worker with the same environment", scenario({ pythons = {} }, function(world)
		helpers.assert_true(world.select())
		local task = world.tasks[1]
		helpers.assert_eq(task.executable, Fixture.LAUNCHER)
		helpers.assert_eq(task.args, { "--managed-pty-worker", "budget" })
		helpers.assert_eq(world.native_handles[1].bound, task, "the private input goes to the task that starts")
		local budget = require("core.timing.engine.timings").sec("llm", "dependency_bootstrap_timeout_ms")
		helpers.assert_eq(world.native_calls, { {
			source = Fixture.SCRIPT,
			environment = {
				{ "PROJECT_ROOT", Fixture.ROOT }, { "ERGOPTI_NATIVE_ARCH", "arm64" }, { "ERGOPTI_NATIVE_PYTHONS", "" },
			},
			timeout_ms = budget * 1000,
		} })
		helpers.assert_eq(world.journal, { "native.mark", "task.start" },
			"neither the Python wrapper nor its network prelude exists on this route")
		helpers.assert_eq(world.preludes, {})
	end))

	helpers.it("forwards a repair and an unknown processor", scenario({ pythons = {} }, function(world)
		world.files[Fixture.VENV] = "directory"
		world.process_arch = "riscv"
		helpers.assert_true(world.select({ repair = true }))
		helpers.assert_eq(world.native_calls[1].environment, {
			{ "PROJECT_ROOT", Fixture.ROOT }, { "ERGOPTI_NATIVE_ARCH", "" }, { "ERGOPTI_NATIVE_PYTHONS", "" },
			{ "ERGOPTI_MLX_REPAIR", "1" },
		})
	end))

	helpers.it("publishes the missing interpreter when nothing could be prepared", scenario({ pythons = {} }, function(world)
		world.native.handle, world.native.ready = false, false
		helpers.assert_eq(world.select(), false)
		assert_refused(world)
		local cause = world.checker.get_failure_cause()
		helpers.assert_eq(cause.kind, "no_native_python")
		helpers.assert_eq(cause.state.kind, "python_missing", "the offer reads why no interpreter fits")
		helpers.assert_eq(cause.repairable, false)
	end))

	helpers.it("forgets a refused preparation that cleaned up after itself", scenario({ pythons = {} }, function(world)
		world.native.ready = false
		helpers.assert_eq(world.select(), false)
		assert_refused(world)
		helpers.assert_eq(world.count("native.rollback"), 1)
		helpers.assert_true(world.pause())
		helpers.assert_eq(world.count("native.rollback"), 1, "a settled preparation is not rolled back again")
	end))
end)

helpers.describe("MLX native receipt that is not cleaned up", function()
	helpers.it("retries an unfinished cleanup before it prepares again", scenario({ pythons = {} }, function(world)
		world.native.ready, world.native.rollback = false, false
		helpers.assert_eq(world.select(), false)
		helpers.assert_eq(#world.native_calls, 1)

		helpers.assert_eq(world.select(), false, "the first receipt is still on disk")
		helpers.assert_eq(#world.native_calls, 1, "a second receipt is never created beside an unsettled one")
		helpers.assert_eq(world.count("native.rollback"), 2)
		local cause = world.checker.get_failure_cause()
		helpers.assert_eq(cause.kind, "no_native_python")
		helpers.assert_eq(cause.state.kind, "python_missing")
		helpers.assert_eq(cause.repairable, false)

		world.native.ready, world.native.rollback = true, true
		helpers.assert_true(world.select())
		helpers.assert_eq(#world.native_calls, 2)
		helpers.assert_eq(world.count("native.rollback"), 3)
		world.tasks[1].finish(0)
		helpers.assert_true(world.checker.is_ready())
		helpers.assert_true(world.pause())
		helpers.assert_eq(world.count("native.rollback"), 3, "the settled receipt is no longer owned")
	end))

	for _, cleaned in ipairs({ true, false }) do
		helpers.it("keeps the receipt owned when its input cannot be bound, cleaned=" .. tostring(cleaned),
			scenario({ pythons = {} }, function(world)
				world.native.bind, world.native.rollback = false, cleaned
				helpers.assert_eq(world.select(), false)
				helpers.assert_eq(world.count("task.start"), 0)
				helpers.assert_eq(world.results, { false })
				helpers.assert_eq(world.checker.get_failure_message(), "mlx.deps_task_create_failed")
				helpers.assert_eq(world.checker.is_task_running(), false)
				helpers.assert_eq(world.count("native.rollback"), 1)
				helpers.assert_eq(world.pause(), cleaned, "a pause waits for a receipt that is still on disk")
				helpers.assert_eq(world.count("native.rollback"), cleaned and 1 or 2)
			end))

		helpers.it("rolls back a start the receipt refused, cleaned=" .. tostring(cleaned),
			scenario({ pythons = {} }, function(world)
				world.native.mark, world.native.rollback = false, cleaned
				helpers.assert_eq(world.select(), false)
				helpers.assert_eq(world.count("task.start"), 0)
				helpers.assert_eq(world.results, { false })
				helpers.assert_eq(world.checker.get_failure_message(), "mlx.deps_task_start_failed")
				helpers.assert_eq(world.checker.is_task_running(), false)
				helpers.assert_eq(world.timers[1].live, false, "no deadline outlives a task that never started")
				helpers.assert_eq(world.count("native.rollback"), 1)
				helpers.assert_eq(world.pause(), cleaned)
			end))
	end
end)
