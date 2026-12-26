--- tests/unit/ai/engine/ollama/deps/test_deps_checker_native_install.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Native Install
--- DESCRIPTION:
--- The download of Ergopti's own runtime runs only under an issued choice that
--- still names the current source and target, and stays current at every step
--- of acquiring, starting and committing the native task.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

local SCRIPT_DIR = F.DRIVER .. "/ai/engine/"

local function timeout_ms()
	return require("core.timing.engine.timings").sec("llm", "dependency_bootstrap_timeout_ms") * 1000
end

--- One recording native PTY capability. `options` sets each refusal.
local function new_pty(options)
	local pty = { executable = "/fixture/guardian", arguments = { "--run" }, rollbacks = 0,
		bound = {}, marks = 0, settled = {} }
	pty.rollback = function()
		pty.rollbacks = pty.rollbacks + 1
		return options.rollback ~= false
	end
	pty.bind_input = function(task)
		pty.bound[#pty.bound + 1] = task
		return options.bind_input ~= false
	end
	pty.mark_start_attempted = function()
		pty.marks = pty.marks + 1
		return options.mark ~= false
	end
	pty.settle = function(code)
		pty.settled[#pty.settled + 1] = code
		return options.settle ~= false
	end
	return pty
end

--- Loads a checker whose managed preparation answers a recording capability.
--- @param options table Refusals; `withdraw_at` numbers the currency query
---   from which the choice stops being current.
local function native(options, body)
	F.run(options.state, function(state, checker)
		local pty = new_pty(options)
		local queries, environments = 0, {}
		local context = {
			is_current = function()
				queries = queries + 1
				if options.withdraw_at and queries >= options.withdraw_at then return false end
				return true
			end,
			bind_environment = function(task)
				environments[#environments + 1] = task
				if options.bind_raises then error("environment") end
				return options.bind_environment ~= false
			end,
		}
		state.managed_prepare = function() return pty, options.prepared ~= false, context end
		local done, verdicts = F.completion()
		local function install()
			return checker.install_native_for_selection("decision", F.RESOLVED_BIN, "native_managed",
				F.NATIVE_DIR, "/models", done)
		end
		body({ state = state, checker = checker, pty = pty, install = install, verdicts = verdicts,
			context = context, environments = environments })
	end)
end

helpers.describe("Ollama native install admission", function()
	helpers.it("prepares the issued choice and runs its guardian", function()
		native({}, function(n)
			helpers.assert_eq(n.install(), true)
			helpers.assert_eq(n.state.native_prepare,
				{ n = 6, "decision", F.RESOLVED_BIN, "native_managed", F.NATIVE_DIR, "/models", timeout_ms() })
			helpers.assert_eq(n.state.stats[1], { SCRIPT_DIR .. "ensure-ollama-native-deps.sh", "mode" })
			helpers.assert_eq(n.state.curl_label, "the Ollama download")
			local task = n.state.tasks[1]
			helpers.assert_eq(task.executable, "/fixture/guardian")
			helpers.assert_eq(task.args, { "--run" })
			helpers.assert_true(n.environments[1] == task)
			helpers.assert_true(n.pty.bound[1] == task)
			helpers.assert_eq(n.pty.marks, 1)
			helpers.assert_eq(task.starts, 1)
			helpers.assert_eq(n.pty.rollbacks, 0)
			helpers.assert_eq(n.state.wrapper_label, nil)
		end)
	end)

	helpers.it("starts the daemon of the runtime it installed over another owner's", function()
		F.run({ resolve = { "/Applications/ollama", nil, "app" } }, function(state, checker)
			state.managed_prepare = function()
				return new_pty({}), true,
					{ is_current = function() return true end, bind_environment = function() return true end }
			end
			helpers.assert_true(checker.install_native_for_selection("decision", "/Applications/ollama",
				"app", F.NATIVE_DIR, "/models"))
			state.tasks[1]:complete(0)
			helpers.assert_eq(#state.daemon_requests, 1)
		end)
	end)

	helpers.it("accepts a choice issued when no runtime existed", function()
		F.run({ resolve = { nil, "absent" } }, function(state, checker)
			state.managed_prepare = function()
				return new_pty({}), true,
					{ is_current = function() return true end, bind_environment = function() return true end }
			end
			helpers.assert_eq(checker.install_native_for_selection("decision", "", nil,
				F.NATIVE_DIR, "/models"), true)
			helpers.assert_eq(#state.tasks, 1)
		end)
	end)

	for _, stale in ipairs({
		{ name = "source path", "/other/ollama", "native_managed", F.NATIVE_DIR },
		{ name = "source kind", F.RESOLVED_BIN, "homebrew", F.NATIVE_DIR },
		{ name = "install target", F.RESOLVED_BIN, "native_managed", "/elsewhere" },
	}) do
		helpers.it("refuses a choice whose " .. stale.name .. " is no longer current", function()
			F.run(nil, function(state, checker)
				local done, verdicts = F.completion()
				helpers.assert_eq(checker.install_native_for_selection("decision", stale[1], stale[2],
					stale[3], "/models", done), false)
				helpers.assert_eq(state.native_prepare, nil)
				helpers.assert_eq(checker.get_state(), "failed")
				helpers.assert_eq(checker.get_failure_message(), "ollama.deps_failed")
				helpers.assert_eq(verdicts, { false })
			end)
		end)
	end
end)

helpers.describe("Ollama native install preparation refusals", function()
	helpers.it("names a refused system downloader and prepares nothing", function()
		native({ state = { curl = { false, "curl is gone" } } }, function(n)
			helpers.assert_eq(n.install(), false)
			helpers.assert_eq(n.checker.get_failure_message(), "curl is gone")
			helpers.assert_eq(n.state.native_prepare, nil)
		end)
	end)

	helpers.it("is refused while another check is running", function()
		native({}, function(n)
			n.checker.check_and_install_deps(nil)
			helpers.assert_eq(n.install(), false)
			helpers.assert_eq(n.state.native_prepare, nil)
			helpers.assert_eq(n.verdicts, {})
		end)
	end)

	for _, refusal in ipairs({
		{ name = "preparation is refused", options = { prepared = false } },
		{ name = "the choice is already stale", options = { withdraw_at = 1 } },
	}) do
		helpers.it("rolls back and fails when " .. refusal.name, function()
			native(refusal.options, function(n)
				helpers.assert_eq(n.install(), false)
				helpers.assert_eq(n.pty.rollbacks, 1)
				helpers.assert_eq(#n.state.tasks, 0)
				helpers.assert_eq(n.checker.get_failure_message(), "ollama.deps_failed")
				helpers.assert_eq(n.verdicts, { false })
				helpers.assert_true(n.checker.provisioning_idle())
			end)
		end)
	end

	for _, broken in ipairs({
		{ name = "no context", context = nil },
		{ name = "no environment binder", context = { is_current = function() return true end } },
		{ name = "no currency query", context = { bind_environment = function() return true end } },
		{ name = "a raising currency query", context = { is_current = function() error("x") end,
			bind_environment = function() return true end } },
	}) do
		helpers.it("fails a preparation that answers " .. broken.name, function()
			F.run(nil, function(state, checker)
				local pty = new_pty({})
				state.managed_prepare = function() return pty, true, broken.context end
				helpers.assert_eq(checker.install_native_for_selection("decision", F.RESOLVED_BIN,
					"native_managed", F.NATIVE_DIR, "/models"), false)
				helpers.assert_eq(pty.rollbacks, 1)
				helpers.assert_eq(#state.tasks, 0)
				helpers.assert_eq(checker.get_failure_message(), "ollama.deps_failed")
			end)
		end)
	end

	helpers.it("keeps a capability whose rollback is refused until a pause joins it", function()
		local options = { prepared = false, rollback = false }
		native(options, function(n)
			n.install()
			helpers.assert_eq(n.checker.provisioning_idle(), false)
			helpers.assert_eq(n.install(), false)
			helpers.assert_eq(n.pty.rollbacks, 1)
			helpers.assert_eq(n.state.owner.pause(), false)
			options.rollback = true
			helpers.assert_eq(n.state.owner.pause(), true)
			helpers.assert_eq(n.pty.rollbacks, 3)
			helpers.assert_true(n.checker.provisioning_idle())
			helpers.assert_eq(n.state.owner.pause(), true)
			helpers.assert_eq(n.pty.rollbacks, 3)
		end)
	end)
end)

helpers.describe("Ollama native install currency", function()
	--- The choice stops being current from the nth query on.
	local steps = {
		{ at = 2, name = "before the task exists", tasks = 0, message = nil },
		{ at = 3, name = "as the task is about to be created", tasks = 0,
			message = "ollama.deps_task_create_failed" },
		{ at = 4, name = "while the environment is bound", tasks = 1,
			message = "ollama.deps_task_create_failed" },
		{ at = 5, name = "before the input is bound", tasks = 1, bound = 0,
			message = "ollama.deps_task_create_failed" },
		{ at = 6, name = "while the input is bound", tasks = 1, bound = 1,
			message = "ollama.deps_task_create_failed" },
		{ at = 7, name = "while the deadline is armed", tasks = 1, message = "ollama.deps_failed" },
		{ at = 8, name = "before the start is marked", tasks = 1, marks = 0,
			message = "ollama.deps_task_start_failed" },
	}
	for _, step in ipairs(steps) do
		helpers.it("rolls back without starting when withdrawn " .. step.name, function()
			native({ withdraw_at = step.at }, function(n)
				helpers.assert_eq(n.install(), false)
				helpers.assert_eq(#n.state.tasks, step.tasks)
				if n.state.tasks[1] then helpers.assert_eq(n.state.tasks[1].starts, 0) end
				if step.bound then helpers.assert_eq(#n.pty.bound, step.bound) end
				if step.marks then helpers.assert_eq(n.pty.marks, step.marks) end
				helpers.assert_eq(n.pty.rollbacks, 1)
				helpers.assert_eq(n.checker.get_failure_message(), step.message)
				helpers.assert_eq(n.verdicts, { false })
				helpers.assert_true(n.checker.provisioning_idle())
			end)
		end)
	end

	helpers.it("keeps both owners when withdrawn after the start was marked", function()
		native({ withdraw_at = 9 }, function(n)
			helpers.assert_eq(n.install(), false)
			helpers.assert_eq(n.state.tasks[1].starts, 0)
			helpers.assert_eq(n.pty.rollbacks, 0)
			helpers.assert_eq(n.checker.get_failure_message(), "ollama.deps_task_start_failed")
			helpers.assert_true(n.checker.is_task_running())
			helpers.assert_eq(F.live_timer(n.state), nil)
			-- Its completion, should one come, releases the retained task.
			n.state.tasks[1]:complete(143)
			helpers.assert_eq(n.checker.is_task_running(), false)
		end)
	end)

	helpers.it("terminates the started task and drops the intent when withdrawn at commit", function()
		native({ withdraw_at = 10 }, function(n)
			helpers.assert_eq(n.install(), false)
			helpers.assert_eq(n.state.tasks[1].starts, 1)
			helpers.assert_eq(n.state.tasks[1].terminations, 1)
			helpers.assert_eq(F.live_timer(n.state), nil)
			n.state.tasks[1]:complete(143)
			helpers.assert_true(n.checker.check_and_install_deps(nil))
			helpers.assert_eq(n.verdicts, {})
		end)
	end)
end)

helpers.describe("Ollama native install binding refusals", function()
	for _, refusal in ipairs({
		{ name = "the environment is refused", options = { bind_environment = false } },
		{ name = "binding the environment raises", options = { bind_raises = true } },
		{ name = "the input is refused", options = { bind_input = false } },
	}) do
		helpers.it("creates no task when " .. refusal.name, function()
			native(refusal.options, function(n)
				helpers.assert_eq(n.install(), false)
				helpers.assert_eq(n.state.tasks[1].starts, 0)
				helpers.assert_eq(n.pty.rollbacks, 1)
				helpers.assert_eq(n.checker.get_failure_message(), "ollama.deps_task_create_failed")
			end)
		end)
	end

	helpers.it("does not start when the start cannot be marked", function()
		native({ mark = false }, function(n)
			helpers.assert_eq(n.install(), false)
			helpers.assert_eq(n.state.tasks[1].starts, 0)
			helpers.assert_eq(n.pty.rollbacks, 1)
			helpers.assert_eq(n.checker.get_failure_message(), "ollama.deps_task_start_failed")
			helpers.assert_true(n.checker.provisioning_idle())
		end)
	end)

	for _, stage in ipairs({
		{ name = "task creation", options = {}, state = { task_refused = true } },
		{ name = "the deadline", options = {}, deadline = true },
		{ name = "the start mark", options = { mark = false } },
	}) do
		helpers.it("retains a refused rollback after a failed " .. stage.name, function()
			local options = stage.options
			options.rollback, options.state = false, stage.state
			native(options, function(n)
				if stage.deadline then n.state.timer_start_mode = function() return "false" end end
				helpers.assert_eq(n.install(), false)
				helpers.assert_eq(n.pty.rollbacks, 1)
				helpers.assert_eq(n.checker.provisioning_idle(), false)
			end)
		end)
	end
end)

helpers.describe("Ollama native install terminal", function()
	helpers.it("publishes nothing until the native receipt settles, then a pause joins it", function()
		local options = { settle = false }
		native(options, function(n)
			n.install()
			local task = n.state.tasks[1]
			task:chunk("OLLAMA_INSTALLING\n", "")
			n.state.ui = {}
			task:complete(0)
			helpers.assert_eq(n.pty.settled, { 0 })
			helpers.assert_eq(n.checker.get_state(), "failed")
			helpers.assert_eq(n.checker.get_failure_message(), "ollama.deps_failed")
			helpers.assert_eq(F.ui(n.state, "set_error")[1].args[1], "ollama.deps_failed")
			helpers.assert_true(F.logged(n.state, "error", "Native Ollama bootstrap retained"))
			helpers.assert_true(n.checker.is_task_running())
			helpers.assert_eq(n.verdicts, {})
			options.settle = true
			helpers.assert_eq(n.state.owner.pause(), true)
			helpers.assert_eq(task.terminations, 0)
			helpers.assert_eq(n.pty.settled, { 0, 0 })
			helpers.assert_eq(n.checker.is_task_running(), false)
		end)
	end)

	helpers.it("still terminates the task while the receipt stays unsettled", function()
		native({ settle = false }, function(n)
			n.install()
			n.state.tasks[1]:complete(0)
			helpers.assert_eq(n.state.owner.pause(), false)
			helpers.assert_eq(n.state.tasks[1].terminations, 1)
		end)
	end)

	helpers.it("publishes no retained verdict while paused", function()
		native({ settle = false }, function(n)
			n.install()
			n.state.paused = true
			n.state.tasks[1]:complete(0)
			helpers.assert_eq(n.checker.get_state(), "pending")
			helpers.assert_eq(F.writes(n.state), "")
		end)
	end)

	helpers.it("logs a failed native run under its own path", function()
		native({}, function(n)
			n.install()
			n.state.tasks[1]:complete(1)
			helpers.assert_true(F.logged(n.state, "error", "path=native_runtime_pty"))
		end)
	end)
end)
