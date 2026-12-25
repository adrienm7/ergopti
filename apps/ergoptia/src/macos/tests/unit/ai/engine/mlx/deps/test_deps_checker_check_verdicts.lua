--- tests/unit/ai/engine/mlx/deps/test_deps_checker_check_verdicts.lua

--- ==============================================================================
--- MODULE: MLX Dependency Checker Verdicts
--- DESCRIPTION:
--- Asks the real checker for its verdict in each state it can be in before the
--- script runs, and states who is answered, what is explained, and that an
--- intent refused before its launch neither runs a script nor blocks the next.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.mlx_deps_world_fixture")
local waiter = World.waiter

--- Makes the runtime's interpreter an Intel executable on an Apple silicon Mac.
local function foreign_interpreter()
	package.loaded["ai.adapters.python_interpreter"]._set_deps({
		read_head = function(path) return path == World.PYTHON and "\207\250\237\254\7\0\0\1" or nil end,
		realpath = function(path) return path end,
		getenv = function() return nil end,
		select_link_target = function() return nil end,
		process_arch = function() return "arm64" end,
	})
end

--- Makes the bootstrap script resolvable through the upward search only.
--- @param world table
--- @param find function Answers the script's path.
local function script_found_by(world, find)
	world.files[helpers.driver_root() .. "ai/engine/ensure-mlx-deps.sh"] = false
	package.loaded["core.fs.engine.paths"].find_from_configdir = find
end

--- Makes the module's own script resolvable again.
--- @param world table
local function script_restored(world)
	world.files[helpers.driver_root() .. "ai/engine/ensure-mlx-deps.sh"] = nil
end





-- =================================
-- =================================
-- ======= 1/ Settled States =======
-- =================================
-- =================================

helpers.describe("An MLX check whose answer is already known", function()
	helpers.it("has nothing to say before the first check", World.scoped(function(_, checker)
		helpers.assert_eq(checker.get_state(), "pending")
		helpers.assert_nil(checker.get_failure_message())
		helpers.assert_nil(checker.get_failure_cause())
	end))

	helpers.it("answers nobody while paused", World.scoped(function(world, checker)
		world.install_runtime()
		world.pause()
		local on_complete, verdicts = waiter()
		helpers.assert_eq(checker.check_and_install_deps(on_complete), false)
		helpers.assert_eq({ verdicts, checker.get_state() }, { {}, "pending" })
		helpers.assert_eq(world.logged("debug"), { "MLX dependency bootstrap rejected by pause admission." })
	end))

	helpers.it("never takes an earlier install for permission to run another", World.scoped(function(world, checker)
		World.start(world, checker).finish(0)
		helpers.assert_eq(checker.get_state(), "ready")
		helpers.assert_true(checker.check_and_install_deps(), "the runtime is not on this disk any more")
		helpers.assert_eq({ checker.get_state(), #world.tasks }, { "missing", 1 })
	end))

	helpers.it("names itself in the record of a waiter that raises", World.scoped(function(world, checker)
		local function raising() error("waiter failed") end
		checker.check_and_install_deps(raising)
		world.install_runtime()
		checker.check_and_install_deps(raising)
		checker.check_and_install_deps(raising)
		world.files = {}
		local task = World.start(world, checker, raising)
		local on_complete, verdicts = waiter()
		checker.check_and_install_deps(on_complete)
		task.finish(1)
		helpers.assert_eq(verdicts, { false }, "one failing waiter does not silence the next")
		checker.check_and_install_deps(raising)
		helpers.assert_eq(#world.callback_labels, 6)
		for _, label in ipairs(world.callback_labels) do
			helpers.assert_eq(label, "MLX dependency on_complete")
		end
	end))

	helpers.it("answers from an installed runtime without the script", World.scoped(function(world, checker)
		local first, first_verdicts = waiter()
		helpers.assert_true(checker.check_and_install_deps(first))
		helpers.assert_eq({ checker.get_state(), checker.get_failure_message() }, { "missing", "mlx.runtime_missing_body" })
		helpers.assert_eq(first_verdicts, { false })
		helpers.assert_eq(world.logged("warn"),
			{ "MLX runtime is not installed; no bootstrap without an MLX backend selection." })
		world.install_runtime()
		world.clear()
		local second, second_verdicts = waiter()
		helpers.assert_true(checker.check_and_install_deps(second))
		helpers.assert_eq(checker.get_state(), "ready")
		helpers.assert_nil(checker.get_failure_message(), "a runtime that appeared leaves nothing to explain")
		helpers.assert_eq(second_verdicts, { true })
		helpers.assert_eq(world.logged("info"),
			{ "MLX runtime already installed (" .. World.PYTHON .. "); reusing it." })
		world.clear()
		helpers.assert_true(checker.check_and_install_deps(second))
		helpers.assert_eq(second_verdicts, { true, true })
		helpers.assert_eq(world.logged("info"), {}, "a ready runtime is not examined again")
		helpers.assert_eq(#world.tasks, 0)
	end))

	helpers.it("gives a reused runtime its own revision", World.scoped(function(world, checker)
		world.install_runtime()
		checker.check_and_install_deps()
		world.files = {}
		World.start(world, checker).finish(1)
		helpers.assert_eq(checker.get_failure_cause().failure_revision, 2)
	end))

end)

helpers.describe("An MLX runtime that changed since the last check", function()
	helpers.it("notices a runtime removed since it was ready", World.scoped(function(world, checker)
		world.install_runtime()
		checker.check_and_install_deps()
		world.files = {}
		world.clear()
		local on_complete, verdicts = waiter()
		helpers.assert_true(checker.check_and_install_deps(on_complete))
		helpers.assert_eq(verdicts, { false })
		helpers.assert_eq(checker.get_state(), "missing")
		helpers.assert_eq(world.logged("info"),
			{ "The MLX runtime was removed since it was last ready; checking it again." })
	end))

	helpers.it("is pending again while a removed runtime is reinstalled", World.scoped(function(world, checker)
		world.install_runtime()
		checker.check_and_install_deps()
		world.files = {}
		World.start(world, checker)
		helpers.assert_eq(checker.get_state(), "pending")
		helpers.assert_nil(checker.get_failure_message())
	end))

	helpers.it("repeats a failure without a second script", World.scoped(function(world, checker)
		World.start(world, checker).finish(1)
		local on_complete, verdicts = waiter()
		helpers.assert_true(checker.check_and_install_deps(on_complete))
		helpers.assert_eq(verdicts, { false })
		helpers.assert_eq({ checker.get_state(), #world.tasks }, { "failed", 1 })
	end))

	helpers.it("rebuilds an installed runtime when a repair is asked for", World.scoped(function(world, checker)
		world.install_runtime()
		local task = World.start(world, checker, nil, { repair = true })
		helpers.assert_contains(task.command(), "ERGOPTI_MLX_REPAIR=1")
	end))

	helpers.it("announces the bootstrap it starts, never a reuse", World.scoped(function(world, checker)
		world.install_runtime()
		checker.check_and_install_deps()
		helpers.assert_eq(world.logged("start"), {})
		world.files = {}
		helpers.assert_true(checker.install_for_selection())
		helpers.assert_eq(world.logged("start"), { "Bootstrapping MLX virtualenv…" })
	end))

	helpers.it("calls a half-installed foreign runtime missing, not broken", World.scoped(function(world, checker)
		world.files[World.PYTHON] = "file"
		foreign_interpreter()
		helpers.assert_true(checker.check_and_install_deps())
		helpers.assert_eq({ checker.get_state(), checker.is_runtime_broken(), checker.get_failure_message() },
			{ "missing", false, "mlx.runtime_missing_body" })
	end))

	helpers.it("keeps why a runtime for another processor is refused", World.scoped(function(world, checker)
		world.install_runtime()
		foreign_interpreter()
		-- The fixture's folder is not on this disk: keep the removal off it.
		local remove, removed = os.remove, {}
		os.remove = function(path) removed[#removed + 1] = path; return true end
		local on_complete, verdicts = waiter()
		local ok, accepted = pcall(checker.check_and_install_deps, on_complete)
		os.remove = remove
		helpers.assert_eq({ ok, accepted }, { true, true })
		helpers.assert_eq(verdicts, { false })
		helpers.assert_eq(removed, { World.FINGERPRINT })
		helpers.assert_eq(world.logged("warn")[1],
			"The MLX venv's Python " .. World.PYTHON .. " is built for x86_64, not this Mac; it is never started.")
		helpers.assert_eq({ checker.get_state(), checker.is_runtime_broken() }, { "missing", true })
		helpers.assert_eq(checker.get_failure_cause().kind, "venv_not_native")
		helpers.assert_contains(checker.get_failure_message(), "mlx.cause_venv_not_native(x86_64)")
	end))
end)





-- ===================================
-- ===================================
-- ======= 2/ Joined Bootstrap =======
-- ===================================
-- ===================================

helpers.describe("An MLX check during its bootstrap", function()
	helpers.it("waits for the one running script", World.scoped(function(world, checker)
		local first, first_verdicts = waiter()
		local second, second_verdicts = waiter()
		local task = World.start(world, checker, first)
		helpers.assert_true(checker.check_and_install_deps(second))
		helpers.assert_true(checker.check_and_install_deps({}), "a caller without a function joins too")
		helpers.assert_eq(world.logged("debug"), {
			"Bootstrap already running — queued on_complete callback (2 total).",
			"Bootstrap already running — queued on_complete callback (2 total).",
		})
		helpers.assert_eq({ first_verdicts, second_verdicts, #world.tasks }, { {}, {}, 1 })
		task.finish(1)
		helpers.assert_eq({ first_verdicts, second_verdicts }, { { false }, { false } })
	end))

	helpers.it("queues only functions, from the first caller on", World.scoped(function(world, checker)
		World.start(world, checker, {})
		checker.check_and_install_deps(function() end)
		helpers.assert_eq(world.logged("debug"),
			{ "Bootstrap already running — queued on_complete callback (1 total)." })
	end))

	helpers.it("is refused while a paused script has not exited", World.scoped(function(world, checker)
		local task = World.start(world, checker)
		world.pause()
		world.paused = false
		world.clear()
		local on_complete, verdicts = waiter()
		helpers.assert_eq(checker.check_and_install_deps(on_complete), false)
		helpers.assert_eq(world.logged("debug"), { "Stale MLX dependency task cannot accept another caller." })
		task.finish(0)
		helpers.assert_eq(verdicts, {}, "a refused caller is not kept waiting")
	end))

	helpers.it("is refused while the boot check owns the intent", World.scoped(function(world, checker)
		helpers.assert_true(checker.schedule_initial_check())
		local on_complete, verdicts = waiter()
		helpers.assert_eq(checker.install_for_selection(on_complete), false)
		helpers.assert_eq({ #world.tasks, #verdicts }, { 0, 0 })
	end))

	helpers.it("is refused by a pause that lands while its intent begins", World.scoped(function(world, checker)
		local on_complete, verdicts = waiter()
		-- Reads: the check's admission, then the intent's own.
		world.pause_after(2)
		helpers.assert_eq(checker.install_for_selection(on_complete), false)
		helpers.assert_true(world.paused)
		helpers.assert_eq({ #world.tasks, #verdicts }, { 0, 0 })
		helpers.assert_eq(world.logged("debug"), { "MLX dependency bootstrap intent acquisition refused." })
	end))
end)





-- ==================================
-- ==================================
-- ======= 3/ Resumed Verdict =======
-- ==================================
-- ==================================

helpers.describe("An MLX verdict a pause interrupted", function()
	for _, case in ipairs({ { code = 0, verdict = true, state = "ready" }, { code = 1, verdict = false, state = "failed" } }) do
		helpers.it("reaches the remaining waiters of a " .. case.state .. " runtime on resume",
			World.scoped(function(world, checker)
				local on_complete, verdicts = waiter()
				local task = World.start(world, checker, function() world.pause() end)
				checker.check_and_install_deps(on_complete)
				world.install_runtime()
				task.finish(case.code)
				helpers.assert_eq({ verdicts, checker.get_state() }, { {}, case.state })
				world.resume()
				helpers.assert_eq({ verdicts, checker.get_state(), #world.tasks }, { { case.verdict }, case.state, 1 })
				helpers.assert_eq(world.logged("error", "llm.dependency_bootstrap_pause_owner"), {}, "the resume succeeded")
				world.files = {}
				helpers.assert_true(checker.install_for_selection(), "the delivered intent is over")
				helpers.assert_eq(#world.tasks, 2)
			end))
	end

	helpers.it("is success when the runtime appeared during the pause", World.scoped(function(world, checker)
		local on_complete, verdicts = waiter()
		local task = World.start(world, checker, on_complete)
		world.pause()
		task.finish(143)
		world.install_runtime()
		world.resume()
		helpers.assert_eq({ verdicts, checker.get_state(), #world.tasks }, { { true }, "ready", 1 })
		helpers.assert_eq(#world.logged("error", "llm.dependency_bootstrap_pause_owner"), 1,
			"only the pause that waited for the script's exit is reported")
		world.files = {}
		helpers.assert_true(checker.install_for_selection(), "the delivered intent is over")
	end))
end)

helpers.describe("An MLX verdict a second pause interrupted during the resume", function()
	--- Ends a bootstrap so that its verdict is still owed when the pause is over.
	--- @param state string "ready", "failed", or "appeared": the runtime came back
	---   while the script was paused.
	local function owe_verdict(world, checker, state, on_complete)
		local appeared = state == "appeared"
		local task = World.start(world, checker, not appeared and function() world.pause() end or nil)
		if on_complete then checker.check_and_install_deps(on_complete) end
		if appeared then world.pause() end
		world.install_runtime()
		task.finish(appeared and 143 or state == "ready" and 0 or 1)
	end

	for _, case in ipairs({
		{ from = "ready", verdict = true, state = "ready" },
		{ from = "failed", verdict = false, state = "failed" },
		{ from = "appeared", verdict = true, state = "ready" },
	}) do
		-- Reads of a replay: the resume's own, the check's admission, the intent's
		-- authority, then the delivery.
		for read = 1, 3 do
			helpers.it("reaches its waiter on the next resume (" .. case.from .. ", admission " .. read .. ")",
				World.scoped(function(world, checker)
					local on_complete, verdicts = waiter()
					owe_verdict(world, checker, case.from, on_complete)
					local message = checker.get_failure_message()
					World.cut_resume(world, read)
					helpers.assert_eq(verdicts, {}, "nothing is announced during the pause")
					world.resume()
					helpers.assert_eq({ verdicts, checker.get_state(), #world.tasks }, { { case.verdict }, case.state, 1 })
					helpers.assert_eq(checker.get_failure_message(), message, "the cause of a failure is kept")
				end))
		end

		helpers.it("is given once when the pause follows its delivery (" .. case.from .. ")",
			World.scoped(function(world, checker)
				local on_complete, verdicts = waiter()
				owe_verdict(world, checker, case.from, on_complete)
				world.resume(4)
				helpers.assert_true(world.paused)
				world.resume()
				helpers.assert_eq({ verdicts, checker.get_state() }, { { case.verdict }, case.state })
			end))
	end

	helpers.it("keeps the intent of a runtime nobody waits for", World.scoped(function(world, checker)
		owe_verdict(world, checker, "appeared")
		World.cut_resume(world, 2)
		helpers.assert_eq(checker.get_state(), "ready")
		-- The second replay already finds the state ready.
		World.cut_resume(world, 2)
		world.resume()
		World.assert_free(world, checker)
	end))

	helpers.it("keeps the intent of a failure nobody waits for", World.scoped(function(world, checker)
		local settled = false
		World.native_transport({
			executable = "/fixture/worker", arguments = {},
			rollback = function() return false end,
			bind_input = function() return true end,
			mark_start_attempted = function() return true end,
			settle = function() return settled end,
		}, true)
		World.start(world, checker).finish(1)
		helpers.assert_eq(checker.get_state(), "failed", "an unproven exit is a failure")
		settled = true
		helpers.assert_true(world.pause())
		World.cut_resume(world, 2)
		world.resume()
		helpers.assert_eq(checker.get_state(), "failed")
		World.assert_free(world, checker)
	end))
end)





-- ====================================
-- ====================================
-- ======= 4/ Refused Preflight =======
-- ====================================
-- ====================================

helpers.describe("An MLX bootstrap refused before its launch", function()
	for _, case in ipairs({
		{ name = "no script", path = nil, message = "ensure-mlx-deps.sh introuvable.",
			log = "Unable to resolve ensure-mlx-deps.sh from current runtime paths — bootstrap aborted." },
		{ name = "a script outside a driver", path = "/tmp/ensure-mlx-deps.sh", message = "Chemin du script MLX invalide.",
			log = "Could not derive HS root from script path '/tmp/ensure-mlx-deps.sh' — bootstrap aborted." },
		{ name = "a script at the disk root", path = "/ai/engine/ensure-mlx-deps.sh", message = "Chemin du script MLX invalide.",
			log = "Could not derive HS root from script path '/ai/engine/ensure-mlx-deps.sh' — bootstrap aborted." },
	}) do
		helpers.it("explains " .. case.name .. " and lets the next selection retry", World.scoped(function(world, checker)
			script_found_by(world, function() return case.path end)
			local on_complete, verdicts = waiter()
			helpers.assert_eq(checker.install_for_selection(on_complete), false)
			helpers.assert_eq(verdicts, { false })
			helpers.assert_eq(world.logged("error"), { case.log })
			helpers.assert_eq({ checker.get_state(), checker.get_failure_message() }, { "failed", case.message })
			helpers.assert_eq(checker.get_failure_cause(),
				{ kind = "exit", line = case.message, repairable = true, failure_revision = 1 })
			script_restored(world)
			helpers.assert_true(checker.install_for_selection())
			helpers.assert_eq(verdicts, { false }, "the first waiter is not answered twice")
		end))
	end

	helpers.it("publishes the exact cause of a repair it must not do", World.scoped(function(world, checker)
		world.links[World.VENV] = true
		local on_complete, verdicts = waiter()
		helpers.assert_eq(checker.install_for_selection(on_complete, { repair = true }), false)
		helpers.assert_eq({ verdicts, checker.get_state(), #world.tasks }, { { false }, "failed", 0 })
		helpers.assert_eq(checker.get_failure_cause(), {
			kind = "foreign_path", path = World.VENV, line = "symbolic link", repairable = false, failure_revision = 1,
		})
		helpers.assert_contains(checker.get_failure_message(), "mlx.cause_foreign_path(" .. World.VENV .. ")")
		helpers.assert_eq(world.logged("error"),
			{ "MLX repair refused: " .. World.VENV .. " is not Ergopti's venv (symbolic link)." })
	end))

	for _, found in ipairs({ false, true }) do
		helpers.it("is no failure when a pause came first" .. (found and " (script found)" or " (no script)"),
			World.scoped(function(world, checker)
				script_found_by(world, function()
					world.pause()
					return found and "/found/ai/engine/ensure-mlx-deps.sh" or nil
				end)
				local on_complete, verdicts = waiter()
				helpers.assert_eq(checker.install_for_selection(on_complete), false)
				helpers.assert_eq({ verdicts, checker.get_state() }, { { false }, "pending" })
				helpers.assert_nil(checker.get_failure_cause())
				script_restored(world)
				world.resume()
				helpers.assert_eq(#world.tasks, 0, "an intent that never launched is not replayed")
				helpers.assert_true(checker.install_for_selection(), "nor does it block the next selection")
			end))

		helpers.it("is launched by the next resume when a pause cuts its replay"
			.. (found and " (script found)" or " (no script)"), World.scoped(function(world, checker)
			local verdicts = {}
			World.start(world, checker, function(ok) verdicts[#verdicts + 1] = ok end)
			world.pause()
			world.task().finish(143)
			script_found_by(world, function()
				world.pause()
				return found and "/found/ai/engine/ensure-mlx-deps.sh" or nil
			end)
			world.resume()
			helpers.assert_true(world.paused)
			helpers.assert_eq({ checker.get_state(), #world.tasks }, { "pending", 1 })
			helpers.assert_nil(checker.get_failure_cause())
			helpers.assert_eq(verdicts, {}, "a paused launch has no verdict yet")
			script_restored(world)
			world.resume()
			helpers.assert_eq(#world.tasks, 2)
			world.task().finish(0)
			helpers.assert_eq(checker.get_state(), "ready")
			helpers.assert_eq(verdicts, { true })
		end))
	end
end)
