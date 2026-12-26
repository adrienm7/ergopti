--- tests/unit/ai/engine/ollama/deps/test_deps_checker_output_evidence.lua

--- ==============================================================================
--- MODULE: Ollama Dependency Checker Output Evidence
--- DESCRIPTION:
--- The failure evidence and the shown cause are built from everything the
--- script delivered, streamed or buffered, finished lines or not, and a window
--- the checker does not hold is never written for them.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.ollama.ollama_deps_fixture")

local function sec(section, key)
	return require("core.timing.engine.timings").sec(section, key)
end

local function running(options, body)
	F.run(options, function(state, checker)
		checker.check_and_install_deps(nil)
		body(state, checker, state.tasks[1])
	end)
end

helpers.describe("Ollama checker failure evidence from both channels", function()
	helpers.it("keeps the lines that were only streamed", function()
		running(nil, function(state, checker, task)
			task:chunk("downloading\n", "disk trouble\n")
			task:complete(1)
			helpers.assert_true(F.logged(state, "error", "last 2 line(s): downloading | disk trouble"))
			helpers.assert_eq(checker.get_failure_message(), "disk trouble")
		end)
	end)

	helpers.it("keeps a streamed line that never ended, one per stream", function()
		running(nil, function(state, _, task)
			task:chunk("half out", "half err")
			task:complete(1)
			helpers.assert_true(F.logged(state, "error", "last 2 line(s): half out | half err"))
		end)
	end)

	helpers.it("keeps a buffered line that never ended, one per stream", function()
		running(nil, function(state, _, task)
			task:complete(1, "final out", "final err")
			helpers.assert_true(F.logged(state, "error", "last 2 line(s): final out | final err"))
		end)
	end)

	helpers.it("says so when nothing was printed, counting no byte", function()
		running(nil, function(state, _, task)
			task.done(1)
			helpers.assert_true(F.logged(state, "error",
				"final stdout=0 stderr=0 bytes; last 0 line(s): none"))
		end)
	end)

	helpers.it("shows no leftover of a first line cut by the tail bound", function()
		running(nil, function(_, checker, task)
			-- "ab", a newline and a progress line: one byte over the bound.
			local progress = "OLLAMA_DOWNLOAD_PROGRESS " .. string.rep("1", 281 - 3 - 25)
			task:complete(1, "", "ab\n" .. progress .. "\n")
			helpers.assert_eq(checker.get_failure_message(), "download_window.error_unknown")
		end)
	end)
end)

helpers.describe("Ollama checker window it keeps between runs", function()
	--- A second run over the window a failed first one opened.
	local function reopened(body)
		running(nil, function(state, checker, task)
			task:complete(1, "", "broke\n")
			checker.check_and_install_deps(nil)
			state.ui = {}
			body(state, state.tasks[2])
		end)
	end

	helpers.it("keeps walking it without opening a second one", function()
		reopened(function(state, task)
			helpers.assert_eq(task:chunk("OLLAMA_VERIFIED\n", ""), true)
			state.ui_active = false
			helpers.assert_eq(task:chunk("OLLAMA_STARTING\n", ""), true)
			helpers.assert_eq(F.writes(state), "set_step,set_step")
		end)
	end)

	helpers.it("asks it nothing more once paused inside the window opening", function()
		running(nil, function(state, _, task)
			state.hooks.show = function() state.paused = true end
			task:chunk("OLLAMA_INSTALLING\n", "")
			helpers.assert_eq(#F.ui(state, "session_id"), 0)
		end)
	end)

	helpers.it("announces no marker once paused on the line before it", function()
		running(nil, function(state, _, task)
			task:chunk("OLLAMA_INSTALLING\n", "")
			state.hooks.append_log = function() state.paused = true end
			helpers.assert_eq(task:chunk("last words\nOLLAMA_VERIFIED\n", ""), false)
			helpers.assert_eq(F.logged(state, "info", "Progress marker 'OLLAMA_VERIFIED'"), false)
		end)
	end)

	for _, case in ipairs({
		{ name = "a progress line", line = "OLLAMA_DOWNLOAD_PROGRESS 2" },
		{ name = "an ordinary line", line = "second" },
	}) do
		helpers.it("consumes " .. case.name .. " no further once a progress write paused", function()
			running(nil, function(state, _, task)
				task:chunk("OLLAMA_INSTALLING\n", "")
				state.hooks.set_progress = function() state.paused = true end
				helpers.assert_eq(task:chunk("OLLAMA_DOWNLOAD_PROGRESS 1\n" .. case.line .. "\n", ""), false)
				helpers.assert_eq(#F.ui(state, "set_progress"), 1)
				helpers.assert_eq(F.logged(state, "info", "[script] second"), false)
			end)
		end)
	end

	helpers.it("writes no error into a window another operation holds, while retained", function()
		F.run({ ui_active = true, ui_session = 5 }, function(state, checker)
			F.managed_preparation(state, { settle = false })
			checker.install_native_for_selection("decision", F.RESOLVED_BIN, "native_managed",
				F.NATIVE_DIR, "/models")
			state.tasks[1]:complete(0)
			helpers.assert_eq(F.writes(state), "")
		end)
	end)

	helpers.it("logs a daemon it cannot wait for as a daemon failure", function()
		running({ candidate = { nil, nil, "pending" }, timer_start_mode = function(timer)
			return timer.delay == sec("llm", "ollama_runtime_metadata_poll_ms") and "false" or "true"
		end }, function(state, _, task)
			task:complete(0)
			helpers.assert_true(F.wrote(state, "error",
				"Ollama daemon start failed (exit=-1) — ollama.daemon_fail"))
		end)
	end)
end)
