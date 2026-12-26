--- tests/unit/ai/ui/menu/models/mutation_ollama/maintenance/test_deletion_refusals.lua

--- ==============================================================================
--- MODULE: Ollama Manager Refused Model Deletion Tests
--- DESCRIPTION:
--- Pins the notice of each refused deletion and the exact task kept until its
--- process has ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local DELETE = "Ollama model delete"
local OWNER = "Ollama model deletion"

local with_ready = Runs.deleting





-- =========================================
-- =========================================
-- ======= 1/ Refused model deletion =======
-- =========================================
-- =========================================

local function reports_an_ollama_that_never()
	World.run({ modes = { ["daemon.accept"] = false } }, function(w)
		w.returned(w.manager.delete_model("a:1", w.callback("on_done")))
		w.skip()
		w.returned(w.probe.done(7, ""))
		w.idle()
		w.expect({
			"notify ollama.starting_title | ollama.service_stopped | info",
			"daemon.ensure_running()",
			"settle child -> true",
			"finish 'Ollama model deletion readiness refusal'",
			"on_done(false)",
			"error: Ollama was not ready to delete a:1: restart_refused.",
			"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_readiness) | error",
			"=> false",
			"idle: true",
		})
	end)
end

local function answers_false_when_the_readiness()
	World.run({ modes = { ["spawn.start"] = false, ["spawn.isSettled"] = true } }, function(w)
		w.returned(w.manager.delete_model("a:1", w.callback("on_done")))
		w.idle()
		w.expect({
			"debug: Deleting Ollama model a:1…",
			"adopt 'Ollama requirement readiness'",
			"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
			"probe.start()",
			"settle child -> true",
			"finish 'Ollama model deletion readiness refusal'",
			"on_done(false)",
			"error: Ollama was not ready to delete a:1: readiness_probe_start_refused.",
			"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_readiness) | error",
			"finish 'Ollama model deletion readiness dispatch refusal'",
			"=> false",
			"idle: true",
		})
	end)
end

local function stays_silent_about_a_readiness()
	World.run(nil, function(w)
		w.manager.delete_model("a:1", w.callback("on_done"))
		w.operation.finish(nil, "test revocation")
		w.skip()
		w.returned(w.probe.done(0, '{"version":"1"}'))
		w.idle()
		w.expect({
			"finish 'Ollama model deletion readiness refusal'",
			"error: Ollama was not ready to delete a:1: stale.",
			"settle child -> true",
			"=> false",
			"idle: true",
		})
	end)
end

local function reports_a_missing_ollama_executable()
	with_ready(nil, function(w)
		w.idle()
		w.expect({
			"settle child -> true",
			"error: Cannot delete a model because Ollama executable resolution failed: nothing installed",
			"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_executable) | error",
			"finish 'Ollama deletion executable refusal'",
			"on_done(false)",
			"=> false",
			"idle: true",
		})
	end, function(w) w.binary = { err = "nothing installed" } end)
end

local function reports_a_task_that_could()
	with_ready({ [DELETE .. ".create"] = World.NIL }, function(w)
		w.idle()
		w.expect({
			"settle child -> true",
			"task 'Ollama model delete': /opt/ollama {rm, a:1}",
			"finish 'Ollama model deletion construction refusal'",
			"on_done(false)",
			"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_creation) | error",
			"=> false",
			"idle: true",
		})
	end)
end

local function drops_or_stops_a_task()
	with_ready({ ["adopt." .. OWNER] = false }, function(w)
		w.idle()
		w.state(OWNER)
		w.expect({
			"settle child -> true",
			"task 'Ollama model delete': /opt/ollama {rm, a:1}",
			"adopt 'Ollama model deletion'",
			"finish 'Ollama deletion adoption refusal'",
			"on_done(false)",
			"=> false",
			"idle: true",
			"state of 'Ollama model deletion': {authorized=false, dispatching=true, requirement_registered=false, settled=true, start_committed=false, termination_accepted=false}",
		})
	end)
	with_ready({
		["adopt." .. OWNER] = false, [DELETE .. ".isRunning"] = World.RAISE, [DELETE .. ".terminate"] = false,
	}, function(w)
		w.idle()
		w.state(OWNER)
		w.expect({
			"settle child -> true",
			"task 'Ollama model delete': /opt/ollama {rm, a:1}",
			"adopt 'Ollama model deletion'",
			"error: Ollama deletion adoption refusal running-state probe raised: scripted failure [traceback].",
			"terminate 'Ollama model delete'",
			"error: Ollama deletion adoption refusal termination refused; exact handle retained: false.",
			"finish 'Ollama deletion adoption refusal'",
			"on_done(false)",
			"=> false",
			"idle: false",
			"state of 'Ollama model deletion': {authorized=false, dispatching=true, requirement_registered=false, settled=false, start_committed=false, termination_accepted=false}",
		})
	end)
end

local function releases_a_task_whose_start()
	with_ready({ [DELETE .. ".start"] = false }, function(w)
		w.idle()
		w.state(OWNER)
		w.expect({
			"settle child -> true",
			"task 'Ollama model delete': /opt/ollama {rm, a:1}",
			"adopt 'Ollama model deletion'",
			"start 'Ollama model delete' as 'Ollama model delete'",
			"settle child -> true",
			"finish 'Ollama model deletion start refusal'",
			"on_done(false)",
			"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_start) | error",
			"=> false",
			"idle: true",
			"state of 'Ollama model deletion': {authorized=false, dispatching=false, requirement_registered=false, settled=true, start_committed=false, termination_accepted=false}",
		})
	end)
end

local function stops_a_task_whose_start()
	with_ready({
		[DELETE .. ".start"] = World.RAISE, [DELETE .. ".isRunning"] = World.RAISE, [DELETE .. ".terminate"] = false,
	}, function(w)
		w.idle()
		w.state(OWNER)
		w.expect({
			"settle child -> true",
			"task 'Ollama model delete': /opt/ollama {rm, a:1}",
			"adopt 'Ollama model deletion'",
			"start 'Ollama model delete' as 'Ollama model delete'",
			"error: Ollama model deletion start raised; exact task retained: scripted failure [traceback].",
			"error: Ollama model deletion start refusal running-state probe raised: scripted failure [traceback].",
			"terminate 'Ollama model delete'",
			"error: Ollama model deletion start refusal termination refused; exact handle retained: false.",
			"finish 'Ollama model deletion start refusal'",
			"on_done(false)",
			"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_start) | error",
			"=> false",
			"idle: false",
			"state of 'Ollama model deletion': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=false, termination_accepted=false}",
		})
	end)
end

local function discards_a_deletion_that_ended()
	local early
	with_ready({ [DELETE .. ".start"] = function(task)
		early = task.done(0, "")
		return false
	end }, function(w)
		w.returned(early)
		w.idle()
		w.state(OWNER)
		w.expect({
			"settle child -> true",
			"task 'Ollama model delete': /opt/ollama {rm, a:1}",
			"adopt 'Ollama model deletion'",
			"start 'Ollama model delete' as 'Ollama model delete'",
			"settle child -> true",
			"finish 'Ollama model deletion terminal'",
			"on_done(false)",
			"finish 'Ollama model deletion start refusal'",
			"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_start) | error",
			"=> false",
			"=> true",
			"idle: true",
			"state of 'Ollama model deletion': {authorized=false, dispatching=false, requirement_registered=false, settled=true, start_committed=false, termination_accepted=false}",
		})
	end)
end

local function publishes_the_first_of_two()
	with_ready({ [DELETE .. ".start"] = function(task)
		task.done(0, "")
		task.done(9, "late")
		return true
	end }, function(w)
		w.idle()
		w.state(OWNER)
		w.expect({
			"settle child -> true",
			"task 'Ollama model delete': /opt/ollama {rm, a:1}",
			"adopt 'Ollama model deletion'",
			"start 'Ollama model delete' as 'Ollama model delete'",
			"timing llm.ollama_delete_timeout_ms",
			"timer after 90.0 s",
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama model deletion terminal'",
			"on_done(true)",
			"notify ollama.deleted_title | ollama.model_deleted(a:1) | success",
			"update_menu()",
			"info: Ollama model a:1 deleted successfully.",
			"=> true",
			"idle: true",
			"state of 'Ollama model deletion': {authorized=true, dispatching=false, requirement_registered=false, settled=true, start_committed=true, termination_accepted=false}",
		})
	end)
end

local function reports_the_failure_that_ended()
	with_ready({ [DELETE .. ".start"] = function(task) task.done(9, "early output"); return true end }, function(w)
		w.expect({
			"settle child -> true",
			"task 'Ollama model delete': /opt/ollama {rm, a:1}",
			"adopt 'Ollama model deletion'",
			"start 'Ollama model delete' as 'Ollama model delete'",
			"timing llm.ollama_delete_timeout_ms",
			"timer after 90.0 s",
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama model deletion terminal'",
			"on_done(false)",
			"error: Ollama could not delete a:1 (exit 9): early output",
			"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_failed) | error",
			"=> false",
		})
	end)
end

local function stops_a_deletion_its_own()
	with_ready({ [DELETE .. ".terminate"] = false }, function(w)
		w.idle()
		w.state(OWNER)
		w.expect({
			"settle child -> true",
			"task 'Ollama model delete': /opt/ollama {rm, a:1}",
			"adopt 'Ollama model deletion'",
			"start 'Ollama model delete' as 'Ollama model delete'",
			"finish 'test revocation'",
			"on_done(false)",
			"timing llm.ollama_delete_timeout_ms",
			"timer after 90.0 s",
			"terminate 'Ollama model delete'",
			"error: Ollama model deletion post-start fence termination refused; exact handle retained: false.",
			"finish 'Ollama model deletion revoked'",
			"=> false",
			"idle: false",
			"state of 'Ollama model deletion': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=true, termination_accepted=false}",
		})
		w.returned(w.tasks[DELETE].done(0, ""))
		w.idle()
		w.expect({
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama model deletion terminal'",
			"=> false",
			"idle: true",
		})
	end, function(w)
		w.modes[DELETE .. ".start"] = function()
			w.operation.finish(nil, "test revocation")
			return true
		end
	end)
end

local function stops_the_exact_task_when_its_owner()
	with_ready({ [DELETE .. ".terminate"] = false }, function(w)
		w.skip()
		w.returned(w.children[OWNER].pause_join())
		w.expect({
			"terminate 'Ollama model delete'",
			"error: Ollama model deletion pause termination refused; exact handle retained: false.",
			"=> false",
		})
		w.returned(w.tasks[DELETE].done(0, ""))
		w.returned(w.children[OWNER].pause_join())
		w.expect({
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama model deletion terminal'",
			"on_done(false)",
			"=> false",
			"=> true",
		})
	end)
end

local function announces_no_deletion_that_had_ended()
	with_ready(nil, function(w)
		w.operation.finish(nil, "test revocation")
		w.skip()
		w.returned(w.tasks[DELETE].done(0, ""))
		w.expect({
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama model deletion terminal'",
			"=> false",
		})
	end)
end

helpers.describe("Ollama manager: refused model deletion", function()
	helpers.it("reports an Ollama that never became ready", reports_an_ollama_that_never)
	helpers.it("answers false when the readiness probe itself is refused", answers_false_when_the_readiness)
	helpers.it("stays silent about a readiness failure of an ended deletion", stays_silent_about_a_readiness)
	helpers.it("reports a missing Ollama executable", reports_a_missing_ollama_executable)
	helpers.it("reports a task that could not be built", reports_a_task_that_could)
	helpers.it("drops or stops a task whose adoption was refused", drops_or_stops_a_task)
	helpers.it("releases a task whose start was refused before it ran", releases_a_task_whose_start)
	helpers.it("stops a task whose start raised in an unknown state", stops_a_task_whose_start)
	helpers.it("discards a deletion that ended inside a refused start", discards_a_deletion_that_ended)
	helpers.it("publishes the first of two terminals inside an accepted start", publishes_the_first_of_two)
	helpers.it("reports the failure that ended inside an accepted start", reports_the_failure_that_ended)
	helpers.it("stops a deletion its own start revoked", stops_a_deletion_its_own)
	helpers.it("stops the exact task when its owner is paused", stops_the_exact_task_when_its_owner)
	helpers.it("announces no deletion whose request had already ended", announces_no_deletion_that_had_ended)
end)
