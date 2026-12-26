--- tests/unit/ai/ui/menu/models/mutation_ollama/maintenance/test_installed_refusals.lua

--- ==============================================================================
--- MODULE: Ollama Manager Refused Model Refresh Tests
--- DESCRIPTION:
--- Pins what happens to the exact list task when its adoption, start,
--- authorization or stop fails.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local LIST = "Ollama installed-model refresh"

local with_enabled = Runs.enabled_later





-- ==================================================
-- ==================================================
-- ======= 1/ Refused installed model refresh =======
-- ==================================================
-- ==================================================

local function releases_the_slot_when_the_task()
	with_enabled({ modes = { [LIST .. ".create"] = World.NIL } }, function(w)
		w.returned(w.manager.get_installed_models())
		w.idle()
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"finish 'Ollama installed-model refresh construction refusal'",
			"=> {}",
			"idle: true",
		})
		w.modes[LIST .. ".create"] = nil
		w.manager.get_installed_models()
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
		})
	end)
end

local function drops_an_unadopted_task_that_never()
	with_enabled({ modes = { ["adopt." .. LIST] = false } }, function(w)
		w.returned(w.manager.get_installed_models())
		w.idle()
		w.state(LIST)
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"finish 'Ollama refresh adoption refusal'",
			"=> {}",
			"idle: true",
			"state of 'Ollama installed-model refresh': {authorized=false, dispatching=true, requirement_registered=false, settled=true, start_committed=false, termination_accepted=false}",
		})
		w.modes["adopt." .. LIST] = nil
		w.manager.get_installed_models()
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
		})
	end)
end

local function stops_an_unadopted_task_whose()
	with_enabled({ modes = {
		["adopt." .. LIST] = false, [LIST .. ".isRunning"] = World.RAISE, [LIST .. ".terminate"] = false,
	} }, function(w)
		w.returned(w.manager.get_installed_models())
		w.idle()
		w.state(LIST)
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"error: Ollama refresh adoption refusal running-state probe raised: scripted failure [traceback].",
			"terminate 'Ollama installed-model refresh'",
			"error: Ollama refresh adoption refusal termination refused; exact handle retained: false.",
			"finish 'Ollama refresh adoption refusal'",
			"=> {}",
			"idle: false",
			"state of 'Ollama installed-model refresh': {authorized=false, dispatching=true, requirement_registered=false, settled=false, start_committed=false, termination_accepted=false}",
		})
		w.modes[LIST .. ".terminate"] = World.RAISE
		w.returned(w.manager.get_installed_models())
		w.expect({
			"terminate 'Ollama installed-model refresh'",
			"error: Ollama installed-model refresh cleanup retry termination refused; exact handle retained: scripted failure [traceback].",
			"=> {}",
		})
		w.modes[LIST .. ".terminate"] = nil
		w.manager.get_installed_models()
		w.expect({
			"terminate 'Ollama installed-model refresh'",
		})
		w.manager.get_installed_models()
		w.expect({})
	end)
end

local function treats_a_task_without_a_running()
	with_enabled({ modes = {
		["adopt." .. LIST] = false, [LIST .. ".isRunning"] = World.ABSENT, [LIST .. ".terminate"] = World.ABSENT,
	} }, function(w)
		w.returned(w.manager.get_installed_models())
		w.idle()
		w.state(LIST)
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"error: Ollama refresh adoption refusal termination refused; exact handle retained: false.",
			"finish 'Ollama refresh adoption refusal'",
			"=> {}",
			"idle: false",
			"state of 'Ollama installed-model refresh': {authorized=false, dispatching=true, requirement_registered=false, settled=false, start_committed=false, termination_accepted=false}",
		})
	end)
end

local function releases_a_task_whose_start()
	with_enabled({ modes = { [LIST .. ".start"] = false } }, function(w)
		w.returned(w.manager.get_installed_models())
		w.idle()
		w.state(LIST)
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			"settle child -> true",
			"finish 'Ollama installed-model refresh start refusal'",
			"=> {}",
			"idle: true",
			"state of 'Ollama installed-model refresh': {authorized=false, dispatching=false, requirement_registered=false, settled=true, start_committed=false, termination_accepted=false}",
		})
		w.modes[LIST .. ".start"] = nil
		w.manager.get_installed_models()
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
		})
	end)
end

local function stops_a_task_whose_start()
	with_enabled({ modes = { [LIST .. ".start"] = World.RAISE, [LIST .. ".isRunning"] = true } }, function(w)
		w.returned(w.manager.get_installed_models())
		w.idle()
		w.state(LIST)
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			"error: Ollama installed-model refresh start raised; exact task retained: scripted failure [traceback].",
			"terminate 'Ollama installed-model refresh'",
			"finish 'Ollama installed-model refresh start refusal'",
			"=> {}",
			"idle: false",
			"state of 'Ollama installed-model refresh': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=false, termination_accepted=true}",
		})
		w.returned(w.tasks[LIST].done(0, "a:1\n"))
		w.returned(w.manager.installed_model_names())
		w.idle()
		w.state(LIST)
		w.expect({
			"settle child -> true",
			"finish 'Ollama installed-model refresh terminal'",
			"=> false",
			"=> nil",
			"idle: true",
			"state of 'Ollama installed-model refresh': {authorized=false, dispatching=false, requirement_registered=false, settled=true, start_committed=false, termination_accepted=true}",
		})
	end)
end

local function names_the_state_probe_and_the_refused()
	with_enabled({ modes = {
		[LIST .. ".start"] = false, [LIST .. ".isRunning"] = World.RAISE, [LIST .. ".terminate"] = World.NIL,
	} }, function(w)
		w.returned(w.manager.get_installed_models())
		w.idle()
		w.state(LIST)
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			"error: Ollama installed-model refresh start refusal running-state probe raised: scripted failure [traceback].",
			"terminate 'Ollama installed-model refresh'",
			"error: Ollama installed-model refresh start refusal termination refused; exact handle retained: nil.",
			"finish 'Ollama installed-model refresh start refusal'",
			"=> {}",
			"idle: false",
			"state of 'Ollama installed-model refresh': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=false, termination_accepted=false}",
		})
	end)
end

local function discards_a_list_that_ended()
	local early
	with_enabled({ modes = { [LIST .. ".start"] = function(task)
		early = task.done(0, "a:1\n")
		return false
	end } }, function(w)
		w.returned(w.manager.get_installed_models())
		w.returned(early)
		w.returned(w.manager.installed_model_names())
		w.idle()
		w.state(LIST)
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			"settle child -> true",
			"finish 'Ollama installed-model refresh terminal'",
			"finish 'Ollama installed-model refresh start refusal'",
			"=> {}",
			"=> true",
			"=> nil",
			"idle: true",
			"state of 'Ollama installed-model refresh': {authorized=false, dispatching=false, requirement_registered=false, settled=true, start_committed=false, termination_accepted=false}",
		})
	end)
end

local function publishes_the_first_of_two()
	with_enabled({ modes = { [LIST .. ".start"] = function(task)
		task.done(0, "a:1\n")
		task.done(0, "b:1\n")
		return true
	end } }, function(w)
		w.returned(w.manager.get_installed_models())
		w.returned(w.manager.installed_model_names())
		w.idle()
		w.state(LIST)
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			"settle child -> true",
			"finish 'Ollama installed-model refresh terminal'",
			"=> {a:1=true}",
			"=> {a:1}",
			"idle: true",
			"state of 'Ollama installed-model refresh': {authorized=true, dispatching=false, requirement_registered=false, settled=true, start_committed=true, termination_accepted=false}",
		})
	end)
end

local function stops_the_task_when_its_start()
	with_enabled({ modes = { [LIST .. ".terminate"] = false } }, function(w)
		w.modes[LIST .. ".start"] = function()
			w.operation.finish(nil, "test revocation")
			return true
		end
		w.returned(w.manager.get_installed_models())
		w.idle()
		w.state(LIST)
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			"finish 'test revocation'",
			"terminate 'Ollama installed-model refresh'",
			"error: Ollama installed-model refresh post-start fence termination refused; exact handle retained: false.",
			"finish 'Ollama installed-model refresh revoked'",
			"=> {}",
			"idle: false",
			"state of 'Ollama installed-model refresh': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=true, termination_accepted=false}",
		})
		w.modes[LIST .. ".terminate"] = nil
		w.manager.get_installed_models()
		w.expect({
			"terminate 'Ollama installed-model refresh'",
		})
	end)
end

local function discards_the_list_of_an_operation()
	with_enabled(nil, function(w)
		w.manager.get_installed_models()
		w.operation.finish(nil, "test revocation")
		w.skip()
		w.returned(w.tasks[LIST].done(0, "a:1\n"))
		w.returned(w.manager.installed_model_names())
		w.idle()
		w.state(LIST)
		w.expect({
			"settle child -> true",
			"finish 'Ollama installed-model refresh terminal'",
			"=> false",
			"=> nil",
			"idle: true",
			"state of 'Ollama installed-model refresh': {authorized=true, dispatching=false, requirement_registered=false, settled=true, start_committed=true, termination_accepted=false}",
		})
	end)
end

helpers.describe("Ollama manager: refused installed model refresh", function()
	helpers.it("releases the slot when the task cannot be built", releases_the_slot_when_the_task)
	helpers.it("drops an unadopted task that never ran and starts afresh next time", drops_an_unadopted_task_that_never)
	helpers.it("stops an unadopted task whose state is unknown, and retries that stop on the next read", stops_an_unadopted_task_whose)
	helpers.it("treats a task without a running-state method as still running", treats_a_task_without_a_running)
	helpers.it("releases a task whose start was refused before it ran", releases_a_task_whose_start)
	helpers.it("stops a task whose start raised after it was acquired", stops_a_task_whose_start)
	helpers.it("names the state probe and the refused stop of a start that failed", names_the_state_probe_and_the_refused)
	helpers.it("discards a list that ended inside a refused start", discards_a_list_that_ended)
	helpers.it("publishes the first of two lists that ended inside an accepted start", publishes_the_first_of_two)
	helpers.it("stops the task when its start revoked the authorization", stops_the_task_when_its_start)
	helpers.it("discards the list of an operation that ended while it ran", discards_the_list_of_an_operation)
end)
