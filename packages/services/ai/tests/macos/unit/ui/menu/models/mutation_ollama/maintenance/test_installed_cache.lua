--- tests/unit/ai/ui/menu/models/mutation_ollama/maintenance/test_installed_cache.lua

--- ==============================================================================
--- MODULE: Ollama Manager Installed Model Cache Tests
--- DESCRIPTION:
--- Pins when the installed models are listed, what the list becomes and how
--- long it stays valid.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local LIST = "Ollama installed-model refresh"

local with_enabled = Runs.enabled_later





-- ========================================
-- ========================================
-- ======= 1/ Installed model cache =======
-- ========================================
-- ========================================

local function runs_nothing_of_ollama_while_the_ai()
	for _, state in ipairs({ { llm_enabled = false }, { llm_enabled = "yes" }, false }) do
		World.run({ deps = { state = state or nil }, defer = true }, function(w)
			w.create()
			w.returned(w.manager.get_installed_models())
			w.returned(w.manager.installed_model_names())
			w.idle()
			w.expect({
				"registry {backend=Ollama, require_owned=false}",
				"create owner 'Ollama model maintenance'",
				"=> {}",
				"=> nil",
				"idle: true",
			})
		end)
	end
end

local function lists_the_models_once_then()
	with_enabled({ now = 500 }, function(w)
		w.returned(w.manager.get_installed_models())
		w.idle()
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			"=> {}",
			"idle: false",
		})
		w.returned(w.tasks[LIST].done(0, "NAME ID SIZE\nzeta:1b abc 1 GB\r\nalpha:latest def\n", ""))
		w.idle()
		w.returned(w.manager.get_installed_models())
		w.returned(w.manager.installed_model_names())
		w.now = 529.9
		w.returned(w.manager.get_installed_models())
		w.expect({
			"settle child -> true",
			"finish 'Ollama installed-model refresh terminal'",
			"=> true",
			"idle: true",
			"=> {alpha:latest=true, zeta:1b=true}",
			"=> {alpha:latest, zeta:1b}",
			"=> {alpha:latest=true, zeta:1b=true}",
		})
		w.now = 530
		w.returned(w.manager.get_installed_models())
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			"=> {alpha:latest=true, zeta:1b=true}",
		})
	end)
end

local function joins_the_running_refresh_instead()
	with_enabled(nil, function(w)
		w.manager.get_installed_models()
		w.skip()
		w.returned(w.manager.get_installed_models())
		w.expect({
			"=> {}",
		})
		w.tasks[LIST].done(0, "a:1\n")
		w.skip()
		w.now = 5000
		w.returned(w.manager.get_installed_models())
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			"=> {a:1=true}",
		})
	end)
end

local function keeps_serving_the_last_list()
	with_enabled(nil, function(w)
		w.manager.get_installed_models()
		w.tasks[LIST].done(0, "a:1\n")
		w.skip()
		w.now, w.deps.state.llm_enabled = 5000, false
		w.returned(w.manager.get_installed_models())
		w.expect({
			"=> {a:1=true}",
		})
	end)
end

local function reads_a_failed_or_unreadable()
	for _, terminal in ipairs({ { 1, "a:1\n" }, { 0, nil }, { 0, "NAME ID\n  indented\n" } }) do
		with_enabled(nil, function(w)
			w.manager.get_installed_models()
			w.skip()
			w.returned(w.tasks[LIST].done(terminal[1], terminal[2]))
			w.returned(w.manager.installed_model_names())
			w.returned(w.manager.get_installed_models())
			w.expect({
				"settle child -> true",
				"finish 'Ollama installed-model refresh terminal'",
				"=> true",
				"=> {}",
				"=> {}",
			})
		end)
	end
end

local function answers_no_model_without_an_error()
	with_enabled({ binary = {}, now = 40 }, function(w)
		w.returned(w.manager.get_installed_models())
		w.idle()
		w.returned(w.manager.installed_model_names())
		w.now = 69
		w.manager.get_installed_models()
		w.expect({
			"finish 'Ollama installed-model refresh without Ollama'",
			"debug: Installed Ollama models: none, Ollama is not installed.",
			"=> {}",
			"idle: true",
			"=> {}",
		})
		w.now = 70
		w.manager.get_installed_models()
		w.expect({
			"finish 'Ollama installed-model refresh without Ollama'",
			"debug: Installed Ollama models: none, Ollama is not installed.",
		})
	end)
end

local function ignores_a_second_terminal_of_the_same()
	with_enabled(nil, function(w)
		w.manager.get_installed_models()
		w.tasks[LIST].done(0, "a:1\n")
		w.skip()
		w.returned(w.tasks[LIST].done(0, "b:1\n"))
		w.returned(w.manager.installed_model_names())
		w.expect({
			"=> false",
			"=> {a:1}",
		})
	end)
end

local function lists_the_models_right_after_the_clock_origin()
	with_enabled({ now = 10 }, function(w)
		w.returned(w.manager.get_installed_models())
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			"=> {}",
		})
	end)
end

helpers.describe("Ollama manager: installed model cache", function()
	helpers.it("runs nothing of Ollama while the AI is off", runs_nothing_of_ollama_while_the_ai)
	helpers.it("lists the models once, then answers from the cache for thirty seconds", lists_the_models_once_then)
	helpers.it("joins the running refresh instead of starting a second one", joins_the_running_refresh_instead)
	helpers.it("keeps serving the last list once the AI is off again", keeps_serving_the_last_list)
	helpers.it("reads a failed or unreadable list as no installed model", reads_a_failed_or_unreadable)
	helpers.it("answers no model, without an error, when Ollama is not installed", answers_no_model_without_an_error)
	helpers.it("ignores a second terminal of the same list", ignores_a_second_terminal_of_the_same)
	helpers.it("lists the models even when the clock starts near zero", lists_the_models_right_after_the_clock_origin)
end)
