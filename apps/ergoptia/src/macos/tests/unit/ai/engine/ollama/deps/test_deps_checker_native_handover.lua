--- tests/unit/ai/engine/ollama/deps/test_deps_checker_native_handover.lua

--- ==============================================================================
--- MODULE: Ollama Native Install Handover
--- DESCRIPTION:
--- The issued choice of a native install can lapse, or the script can pause, in
--- the middle of its launch, and a guardian may refuse to be rolled back. The
--- next install waits for that rollback and nothing runs under a lapsed choice.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

--- Asks for the native install.
local function install(checker, done)
	return checker.install_native_for_selection("decision", F.RESOLVED_BIN, "native_managed",
		F.NATIVE_DIR, "/models", done)
end

--- Numbers the currency queries of one install that commits.
local function currency_queries()
	local queries = 0
	F.run({}, function(state, checker)
		F.managed_preparation(state)
		local guardian, prepared, context = state.managed_prepare()
		local current = context.is_current
		context.is_current = function() queries = queries + 1; return current() end
		state.managed_prepare = function() return guardian, prepared, context end
		helpers.assert_eq(install(checker), true)
	end)
	return queries
end

helpers.describe("Ollama native install handed over", function()
	helpers.it("starts no daemon for a script that ended inside its start, once the choice lapsed", function()
		local last = currency_queries()
		F.run({}, function(state, checker)
			F.managed_preparation(state, { lapses_at = last })
			state.start_hook = function(task) task:complete(0) end
			helpers.assert_eq(install(checker), false)
			helpers.assert_eq(#state.daemon_requests, 0)
			helpers.assert_eq(checker.is_task_running(), false)
		end)
	end)

	helpers.it("frees the backend when the pause lands between the commit and the launch's end", function()
		local last = currency_queries()
		F.run({}, function(state, checker)
			F.managed_preparation(state)
			local guardian, prepared, context = state.managed_prepare()
			local queries = 0
			context.is_current = function()
				queries = queries + 1
				if queries == last then
					state.epoch = state.epoch + 1
					state.owner.pause()
					state.paused = true
				end
				return true
			end
			state.managed_prepare = function() return guardian, prepared, context end
			helpers.assert_eq(install(checker), false)
			state.tasks[1]:complete(143)
			state.paused, state.epoch = false, state.epoch + 1
			helpers.assert_true(state.owner.resume())
			F.live_timer(state, 0):fire()
			helpers.assert_eq(F.logged(state, "error", "replay refused"), false)
			helpers.assert_true(checker.check_and_install_deps(nil), "the backend accepts the next check")
		end)
	end)

	helpers.it("prepares nothing while an earlier guardian refuses its rollback", function()
		F.run({}, function(state, checker)
			local refuses, prepared = true, 0
			state.managed_prepare = function()
				prepared = prepared + 1
				return { rollback = function() return not refuses end }, false, nil
			end
			local done, verdicts = F.completion()
			helpers.assert_eq(install(checker, done), false)
			helpers.assert_eq(checker.provisioning_idle(), false)
			helpers.assert_eq(checker.check_and_install_deps(nil, nil, { source_path = F.RESOLVED_BIN,
				source_kind = "native_managed", native_target = F.NATIVE_DIR }), false)
			helpers.assert_eq(checker.get_failure_message(), "ollama.deps_failed")
			helpers.assert_eq(prepared, 1)
			refuses = false
			helpers.assert_eq(checker.check_and_install_deps(nil, nil, { source_path = F.RESOLVED_BIN,
				source_kind = "native_managed", native_target = F.NATIVE_DIR }), false)
			helpers.assert_eq(prepared, 2)
			helpers.assert_eq(verdicts, { false })
		end)
	end)
end)
