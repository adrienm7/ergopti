--- tests/unit/ai/ui/menu/models/mutation_ollama/requirements/test_reentrant_checks.lua

--- ==============================================================================
--- MODULE: Ollama Manager Re-entrant Requirement Tests
--- DESCRIPTION:
--- Pins the answer of a requirement check whose caller, model list or neighbor
--- changes from inside the step that is being judged.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local LIST = "Ollama model requirement check"
local HEALTHY = '{"version":"1"}'

--- Counts the recorded lines starting with `prefix`.
local function count(w, prefix)
	local n = 0
	for _, line in ipairs(w.log) do
		if line:find(prefix, 1, true) == 1 then n = n + 1 end
	end
	return n
end

local function refuses_a_check_without_a_model_whose_caller_left()
	World.run(nil, function(w)
		local fresh = Runs.freshness()
		fresh.left = 1
		helpers.assert_eq(w.manager.check_requirements("", w.callback("success"), w.callback("cancel"),
			{ is_current = fresh.is_current }), false)
		helpers.assert_eq(count(w, "cancel(stale)"), 1)
		helpers.assert_eq(count(w, "success("), 0)
	end)
end

local function releases_a_list_that_ended_inside_its_refused_start()
	local modes = {
		[LIST .. ".start"] = function(task) task.done(0, "gemma4:e2b\n"); return false end,
		[LIST .. ".isRunning"] = World.RAISE,
	}
	Runs.answered({ modes = modes }, function(w)
		helpers.assert_eq(count(w, "terminate '" .. LIST .. "'"), 0)
		helpers.assert_eq(count(w, "cancel(task_start_refused)"), 1)
		helpers.assert_eq(w.module.migration_idle(), true)
	end)
end

local function accepts_a_check_that_shares_its_probe_with_a_paused_deletion()
	Runs.controlled({ enabled = false }, function(w)
		w.create()
		w.modes["spawn.start"] = function(handle)
			helpers.assert_eq(w.manager.delete_model("a:1", w.callback("deleted")), true)
			handle.done(0, HEALTHY)
			return true
		end
		w.modes[LIST .. ".start"] = function()
			w.pause_owner.pause()
			return true
		end
		w.skip()
		Runs.check(w, "check")
		helpers.assert_eq(w.log[#w.log], "=> true")
		helpers.assert_eq(count(w, "check.cancel("), 0)
		helpers.assert_eq(count(w, "deleted(false)"), 1)
		helpers.assert_eq(count(w, "task 'Ollama model delete'"), 0)
	end)
end

helpers.describe("Ollama manager: re-entrant requirement check", function()
	helpers.it("refuses a check without a model whose caller left while it was accepted",
		refuses_a_check_without_a_model_whose_caller_left)
	helpers.it("releases a model list that ended inside its refused start, without asking its state",
		releases_a_list_that_ended_inside_its_refused_start)
	helpers.it("accepts a check that shares its probe with a deletion paused meanwhile",
		accepts_a_check_that_shares_its_probe_with_a_paused_deletion)
end)
