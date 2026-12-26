--- tests/unit/ai/ui/menu/models/mutation_ollama/requirements/test_model_list.lua

--- ==============================================================================
--- MODULE: Ollama Manager Requirement Model List Tests
--- DESCRIPTION:
--- Pins how the installed models are read, and what a refused or paused list
--- leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local LIST = "Ollama model requirement check"
local OWNER = "Ollama model-list requirement"
local HTTP = "Ollama requirement loadability HTTP"

local with_ready = Runs.answered
local with_list = Runs.listed





-- =========================================
-- =========================================
-- ======= 1/ Requirement model list =======
-- =========================================
-- =========================================

--- Lists the models of one check and records what it does with them.
local function listed(model, list, expected)
	with_list({ model = model, list = list }, function(w) w.expect(expected) end)
end

local function loads_the_registry_name_of_an_installed()
	listed("gemma", "NAME\ngemma4:e2b x\n", {
		"settle child -> true",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=gemma4:e2b, options={num_predict=1, thinking_budget=0}, stream=false, think=think:gemma4:e2b}",
		"http.onSettled()",
		"=> ",
	})
	listed("hosted", "user/hosted:1\n", {
		"settle child -> true",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=user/hosted:1, options={num_predict=1, thinking_budget=0}, stream=false, think=think:user/hosted:1}",
		"http.onSettled()",
		"=> ",
	})
	listed("plain", "plain:2\n", {
		"settle child -> true",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=plain:2, options={num_predict=1, thinking_budget=0}, stream=false, think=think:plain:2}",
		"http.onSettled()",
		"=> ",
	})
	listed("same", "same:latest\n", {
		"settle child -> true",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=same, options={num_predict=1, thinking_budget=0}, stream=false, think=think:same}",
		"http.onSettled()",
		"=> ",
	})
	listed("unknown", "x\r\nunknown:latest y\r\n", {
		"settle child -> true",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=unknown, options={num_predict=1, thinking_budget=0}, stream=false, think=think:unknown}",
		"http.onSettled()",
		"=> ",
	})
end

local function downloads_a_model_the_list()
	listed("unknown", "NAME\nunknown:2\n", {
		"settle child -> true",
		"receipt.handles(/opt/ollama)",
		"window.show({kind=ollama_model, model=unknown, terminal_cmd=ollama pull 'unknown'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(unknown, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"closeInput 'Ollama model pull'",
		"=> ",
	})
	listed("NAME", "NAME ID\n", {
		"settle child -> true",
		"receipt.handles(/opt/ollama)",
		"window.show({kind=ollama_model, model=NAME, terminal_cmd=ollama pull 'NAME'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(NAME, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"closeInput 'Ollama model pull'",
		"=> ",
	})
end

local function downloads_the_model_when_the_list()
	with_list({ code = 1 }, function(w)
		w.expect({
			"settle child -> true",
			"receipt.handles(/opt/ollama)",
			"window.show({kind=ollama_model, model=gemma, terminal_cmd=ollama pull 'gemma4:e2b'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"receipt.prepare_owned(gemma4:e2b, 11435, /native/python3)",
			"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
			"adopt 'Ollama requirement pull'",
			"managed.bind_input(<Ollama model pull>)",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"closeInput 'Ollama model pull'",
			"=> ",
		})
	end)
	with_ready({}, function(w)
		w.skip()
		w.returned(w.tasks[LIST].done(0, nil))
		w.expect({
			"settle child -> true",
			"receipt.handles(/opt/ollama)",
			"window.show({kind=ollama_model, model=gemma, terminal_cmd=ollama pull 'gemma4:e2b'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"receipt.prepare_owned(gemma4:e2b, 11435, /native/python3)",
			"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
			"adopt 'Ollama requirement pull'",
			"managed.bind_input(<Ollama model pull>)",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"closeInput 'Ollama model pull'",
			"=> ",
		})
	end)
end

local function ignores_a_second_terminal_of_the_same()
	with_list({}, function(w)
		w.skip()
		w.returned(w.tasks[LIST].done(0, ""))
		w.expect({
			"=> false",
		})
	end)
end

local function reports_a_missing_executable_or_a_list()
	with_ready({ prepare = function(w) w.binary = { err = "gone" } end }, function(w)
		w.idle()
		w.expect({
			"settle child -> true",
			"error: Cannot check model requirements because Ollama executable resolution failed: gone",
			"finish 'Ollama requirement cancellation' with a callback",
			"cancel(binary_unavailable)",
			"=> false",
			"idle: true",
		})
	end)
	with_ready({ modes = { [LIST .. ".create"] = World.NIL } }, function(w)
		w.idle()
		w.expect({
			"settle child -> true",
			"task 'Ollama model requirement check': /opt/ollama {list}",
			"finish 'Ollama requirement cancellation' with a callback",
			"cancel(task_construction_failed)",
			"=> false",
			"idle: true",
		})
	end)
end

--- Runs a list whose launch is refused in one way.
local function refused(modes, expected)
	with_ready({ modes = modes }, function(w)
		w.idle()
		w.state(OWNER)
		w.expect(expected)
	end)
end

local function drops_or_stops_a_list()
	refused({ ["adopt." .. OWNER] = false }, {
		"settle child -> true",
		"task 'Ollama model requirement check': /opt/ollama {list}",
		"adopt 'Ollama model-list requirement'",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(requirement_owner_adoption_refused)",
		"=> false",
		"idle: true",
		"state of 'Ollama model-list requirement': {authorized=true, dispatching=true, requirement_registered=false, settled=true, start_committed=false, termination_accepted=false}",
	})
	local modes = {
		["adopt." .. OWNER] = false, [LIST .. ".isRunning"] = World.RAISE, [LIST .. ".terminate"] = false,
	}
	refused(modes, {
		"settle child -> true",
		"task 'Ollama model requirement check': /opt/ollama {list}",
		"adopt 'Ollama model-list requirement'",
		"error: Ollama model-list adoption refusal running-state probe raised: scripted failure [traceback].",
		"terminate 'Ollama model requirement check'",
		"error: Ollama model-list adoption refusal termination refused; exact handle retained: false.",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(requirement_owner_adoption_refused)",
		"=> false",
		"idle: false",
		"state of 'Ollama model-list requirement': {authorized=false, dispatching=true, requirement_registered=false, settled=false, start_committed=false, termination_accepted=false}",
	})
end

local function drops_or_stops_a_list_whose()
	refused({ [LIST .. ".start"] = false }, {
		"settle child -> true",
		"task 'Ollama model requirement check': /opt/ollama {list}",
		"adopt 'Ollama model-list requirement'",
		"start 'Ollama model requirement check' as 'Ollama model requirement check'",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(task_start_refused)",
		"=> false",
		"idle: true",
		"state of 'Ollama model-list requirement': {authorized=false, dispatching=false, requirement_registered=false, settled=true, start_committed=false, termination_accepted=false}",
	})
	local modes = {
		[LIST .. ".start"] = World.NIL, [LIST .. ".isRunning"] = World.RAISE, [LIST .. ".terminate"] = false,
	}
	refused(modes, {
		"settle child -> true",
		"task 'Ollama model requirement check': /opt/ollama {list}",
		"adopt 'Ollama model-list requirement'",
		"start 'Ollama model requirement check' as 'Ollama model requirement check'",
		"error: Ollama model-list start refusal running-state probe raised: scripted failure [traceback].",
		"terminate 'Ollama model requirement check'",
		"error: Ollama model-list start refusal termination refused; exact handle retained: false.",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(task_start_refused)",
		"=> false",
		"idle: false",
		"state of 'Ollama model-list requirement': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=false, termination_accepted=false}",
	})
	refused({ [LIST .. ".start"] = function(task) task.done(0, "gemma4:e2b\n"); return false end }, {
		"settle child -> true",
		"task 'Ollama model requirement check': /opt/ollama {list}",
		"adopt 'Ollama model-list requirement'",
		"start 'Ollama model requirement check' as 'Ollama model requirement check'",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(task_start_refused)",
		"=> false",
		"idle: true",
		"state of 'Ollama model-list requirement': {authorized=false, dispatching=false, requirement_registered=false, settled=true, start_committed=false, termination_accepted=false}",
	})
end

local function reads_the_first_of_two()
	local modes = { [LIST .. ".start"] = function(task)
		local early = task.done(0, "gemma4:e2b\n")
		task.done(1, "")
		return early
	end }
	refused(modes, {
		"settle child -> true",
		"task 'Ollama model requirement check': /opt/ollama {list}",
		"adopt 'Ollama model-list requirement'",
		"start 'Ollama model requirement check' as 'Ollama model requirement check'",
		"settle child -> true",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=gemma4:e2b, options={num_predict=1, thinking_budget=0}, stream=false, think=think:gemma4:e2b}",
		"http.onSettled()",
		"=> true",
		"idle: false",
		"state of 'Ollama model-list requirement': {authorized=true, dispatching=false, requirement_registered=false, settled=true, start_committed=true, termination_accepted=false}",
	})
end

local function stops_the_list_when_its_owner()
	with_ready({}, function(w)
		w.skip()
		w.returned(w.children[OWNER].pause_join())
		w.state(OWNER)
		w.returned(w.tasks[LIST].done(0, "gemma4:e2b\n"))
		w.state(OWNER)
		w.idle()
		w.expect({
			"terminate 'Ollama model requirement check'",
			"=> false",
			"state of 'Ollama model-list requirement': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=true, termination_accepted=true}",
			"settle child -> true",
			"=> true",
			"state of 'Ollama model-list requirement': {authorized=false, dispatching=false, requirement_registered=false, settled=true, start_committed=true, termination_accepted=true}",
			"idle: false",
		})
	end)
	with_ready({ modes = { [LIST .. ".terminate"] = false } }, function(w)
		w.skip()
		w.returned(w.children[OWNER].pause_join())
		w.expect({
			"terminate 'Ollama model requirement check'",
			"error: Ollama model-list requirement termination refused; exact handle retained: false.",
			"=> false",
		})
	end)
end

local function answers_stale_when_the_caller()
	local current = true
	with_ready({ opts = { is_current = function() return current end } }, function(w)
		w.skip()
		current = false
		w.returned(w.tasks[LIST].done(0, "gemma4:e2b\n"))
		w.idle()
		w.expect({
			"settle child -> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"cancel(stale)",
			"=> ",
			"idle: true",
		})
	end)
end

local function stays_silent_when_the_check()
	with_ready({}, function(w)
		w.operation.finish(nil, "test revocation")
		w.skip()
		w.returned(w.tasks[LIST].done(0, "gemma4:e2b\n"))
		w.idle()
		w.expect({
			"settle child -> true",
			"=> true",
			"idle: true",
		})
	end)
end

helpers.describe("Ollama manager: requirement model list", function()
	helpers.it("loads the registry name of an installed model", loads_the_registry_name_of_an_installed)
	helpers.it("downloads a model the list does not name", downloads_a_model_the_list)
	helpers.it("downloads the model when the list failed or could not be read", downloads_the_model_when_the_list)
	helpers.it("ignores a second terminal of the same list", ignores_a_second_terminal_of_the_same)
	helpers.it("reports a missing executable, or a list that could not be built", reports_a_missing_executable_or_a_list)
	helpers.it("drops or stops a list the registry will not adopt", drops_or_stops_a_list)
	helpers.it("drops or stops a list whose start was refused", drops_or_stops_a_list_whose)
	helpers.it("reads the first of two lists that ended inside an accepted start", reads_the_first_of_two)
	helpers.it("stops the list when its owner is paused, and stays silent when it ends", stops_the_list_when_its_owner)
	helpers.it("answers stale when the caller left while the list ran", answers_stale_when_the_caller)
	helpers.it("stays silent when the check had ended while the list ran", stays_silent_when_the_check)
end)
