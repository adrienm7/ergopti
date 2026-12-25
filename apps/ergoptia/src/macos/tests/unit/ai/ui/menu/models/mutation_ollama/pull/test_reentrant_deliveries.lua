--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_reentrant_deliveries.lua

--- ==============================================================================
--- MODULE: Ollama Manager Re-entrant Deliveries
--- DESCRIPTION:
--- What a delivery that arrives from inside the step it follows must not do: a
--- second completion, a warm-up started while it was armed, a daemon handle whose
--- caller paused as it was observed, and a cleanup asked for without any pull.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama_world")

--- Counts the recorded lines starting with `prefix`.
local function count(w, prefix)
	local n = 0
	for _, line in ipairs(w.log) do
		if line:find(prefix, 1, true) == 1 then n = n + 1 end
	end
	return n
end

helpers.describe("Ollama manager: re-entrant deliveries", function()
	helpers.it("settles a pull once when its completion arrives again from inside", function()
		World.run({ modes = {} }, function(w)
			w.pull()
			w.skip()
			local calls = 0
			w.modes["receipt.retire"] = function()
				calls = calls + 1
				if calls == 1 then w.pull_task.done(1, "", "") end
				return true
			end
			w.pull_task.done(1, "", "")
			helpers.assert_eq(calls, 1)
		end)
	end)

	helpers.it("refuses a warm-up whose timer delivered while it was being armed", function()
		World.run({ deps = { state = { llm_enabled = true } }, defer = true }, function(w)
			w.modes["timer.after"] = function(handle)
				handle.fn()
				return handle, true
			end
			w.create()
			helpers.assert_eq(count(w, "task 'Ollama installed-model refresh'"), 0)
			helpers.assert_eq(count(w, "timer cancel"), 1)
		end)
	end)

	helpers.it("hands the daemon no handle whose caller paused while it was being observed", function()
		Runs.probed(nil, function(w)
			w.probe.done(1, "")
			local accepted = w.daemon.on_acquired({ onSettled = function()
				w.manager.pause_requirements(w.owner)
				return true
			end })
			helpers.assert_eq(accepted, false)
		end)
	end)

	helpers.it("ignores the pull's completion repeated while a cleanup retires it", function()
		Runs.pending(nil, function(w)
			helpers.assert_eq(w.clean(), true)
			local repeated = false
			w.modes["receipt.retire"] = function()
				if not repeated then
					repeated = true
					w.pull_task.done(78, "", "")
				end
				return true
			end
			w.tasks["Ollama pending pull cleanup"].done(0)
			helpers.assert_eq(repeated, true)
			helpers.assert_eq(count(w, "error:"), 0)
		end)
	end)

	helpers.it("has no cleanup to join without a pending pull", function()
		World.run(nil, function(w)
			w.deps.active_tasks = nil
			helpers.assert_eq(w.manager.cleanup_pending_pull(nil), false)
			helpers.assert_eq(w.manager.cleanup_pending_pull({}), false)
		end)
	end)
end)
