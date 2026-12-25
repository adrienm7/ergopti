--- tests/unit/ai/engine/ollama/deps/test_deps_checker_deadline_waiters.lua

--- ==============================================================================
--- MODULE: Callers Of A Timed-Out Or Lapsed Ollama Install
--- DESCRIPTION:
--- Every caller waiting for an install that timed out hears it failed, and an
--- install whose choice lapsed as it started leaves the checker usable.
---
--- ROOT CAUSE ENCODED:
--- The deadline forgot the callers a pause kept it from answering, and a choice
--- that lapsed right after the commit kept its intent for ever, so every later
--- check was refused until the user paused and resumed the script.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

helpers.describe("an Ollama install that timed out or lapsed", function()
	helpers.it("answers all its callers once, across the pause of one of them", function()
		F.run(nil, function(state, checker)
			local heard = {}
			checker.check_and_install_deps(function(ok)
				heard[#heard + 1] = "first=" .. tostring(ok)
				state.epoch, state.paused = state.epoch + 1, true
				state.owner.pause()
			end)
			checker.check_and_install_deps(function(ok) heard[#heard + 1] = "second=" .. tostring(ok) end)
			local deadline = require("core.timing.engine.timings").sec("llm", "dependency_bootstrap_timeout_ms")
			F.live_timer(state, deadline):fire()
			helpers.assert_eq(heard, { "first=false" }, "nothing more is said while paused")
			state.tasks[1]:complete(143)
			state.epoch, state.paused = state.epoch + 1, false
			helpers.assert_true(state.owner.resume())
			F.live_timer(state, 0):fire()
			helpers.assert_eq(heard, { "first=false", "second=false" })
			helpers.assert_eq(#state.tasks, 1, "a timed-out install is not run again by itself")
			helpers.assert_true(checker.check_and_install_deps(nil), "and the next check may start")
		end)
	end)

	helpers.it("accepts the next check after a choice that lapsed as it started", function()
		F.run(nil, function(state, checker)
			F.managed_preparation(state, { lapses_at = 11 })
			helpers.assert_eq(checker.install_native_for_selection("decision", F.RESOLVED_BIN,
				"native_managed", F.NATIVE_DIR, "/models"), false)
			helpers.assert_eq(#state.tasks, 1)
			helpers.assert_eq(state.tasks[1].starts, 1, "the choice lapsed after the start")
			state.tasks[1]:complete(143)
			helpers.assert_true(checker.check_and_install_deps(nil))
		end)
	end)
end)
