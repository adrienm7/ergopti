--- tests/unit/ai/ui/menu/models/mutation_ollama/maintenance/test_late_answers.lua

--- ==============================================================================
--- MODULE: Ollama Manager Late Maintenance Answers Tests
--- DESCRIPTION:
--- Pins that a refused list task cannot disturb the next one, and that the
--- warm-up timer is given back once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local LIST = "Ollama installed-model refresh"





-- ===========================================
-- ===========================================
-- ======= 1/ Late maintenance answers =======
-- ===========================================
-- ===========================================

local function ignores_the_end_of_a_refused_task()
	Runs.enabled_later({ modes = { [LIST .. ".create"] = World.NIL } }, function(w)
		local tasks = package.loaded["core.process.adapters.task_lifecycle"]
		local native, refused_end = tasks.native, nil
		tasks.native = function(label, executable, on_done, ...)
			refused_end = refused_end or on_done
			return native(label, executable, on_done, ...)
		end
		w.manager.get_installed_models()
		w.modes[LIST .. ".create"] = nil
		w.manager.get_installed_models()
		w.skip()
		w.returned(refused_end(0, "ghost:1\n"))
		w.returned(w.manager.get_installed_models())
		w.returned(w.tasks[LIST].done(0, "a:1\n"))
		w.returned(w.manager.get_installed_models())
		w.expect({
			"=> false",
			"=> {}",
			"settle child -> true",
			"finish 'Ollama installed-model refresh terminal'",
			"=> true",
			"=> {a:1=true}",
		})
	end)
end

local function gives_the_warm_up_timer_back_once()
	Runs.controlled({ modes = { ["timer.cancel"] = false } }, function(w)
		w.create()
		w.skip()
		w.returned(w.pause_owner.pause())
		w.modes["timer.cancel"] = nil
		w.returned(w.pause_owner.pause())
		w.idle()
		w.expect({
			"timer cancel",
			"timer observed",
			"=> false",
			"timer cancel",
			"settle child -> true",
			"settle child -> false",
			"=> true",
			"idle: true",
		})
	end)
end

helpers.describe("Ollama manager: late maintenance answers", function()
	helpers.it("ignores the late end of a refused list task while the next one runs", ignores_the_end_of_a_refused_task)
	helpers.it("gives a warm-up timer that first refused its stop back once", gives_the_warm_up_timer_back_once)
end)
