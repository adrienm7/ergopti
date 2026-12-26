--- tests/unit/ai/ui/menu/models/mutation_ollama/maintenance/test_deletion.lua

--- ==============================================================================
--- MODULE: Ollama Manager Model Deletion Tests
--- DESCRIPTION:
--- Pins the deletion of a model, the single answer its caller gets, and the
--- timeout that stops it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local DELETE = "Ollama model delete"
local OWNER = "Ollama model deletion"

local with_ready = Runs.deleting





-- =================================
-- =================================
-- ======= 1/ Model deletion =======
-- =================================
-- =================================

local function probes_ollama_removes_the_model()
	World.run(nil, function(w)
		w.deps.update_menu = w.callback("update_menu")
		w.returned(w.manager.delete_model("a:1", w.callback("on_done")))
		w.idle()
		w.expect({
			"debug: Deleting Ollama model a:1…",
			"adopt 'Ollama requirement readiness'",
			"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
			"probe.start()",
			"=> true",
			"idle: false",
		})
		w.returned(w.probe.done(0, '{"version":"1"}'))
		w.state(OWNER)
		w.expect({
			"settle child -> true",
			"task 'Ollama model delete': /opt/ollama {rm, a:1}",
			"adopt 'Ollama model deletion'",
			"start 'Ollama model delete' as 'Ollama model delete'",
			"timing llm.ollama_delete_timeout_ms",
			"timer after 90.0 s",
			"=> true",
			"state of 'Ollama model deletion': {authorized=true, dispatching=false, requirement_registered=true, settled=false, start_committed=true, termination_accepted=false}",
		})
		w.returned(w.tasks[DELETE].done(0, "deleted"))
		w.state(OWNER)
		w.idle()
		w.expect({
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama model deletion terminal'",
			"on_done(true)",
			"notify ollama.deleted_title | ollama.model_deleted(a:1) | success",
			"update_menu()",
			"info: Ollama model a:1 deleted successfully.",
			"=> true",
			"state of 'Ollama model deletion': {authorized=true, dispatching=false, requirement_registered=false, settled=true, start_committed=true, termination_accepted=false}",
			"idle: true",
		})
		w.returned(w.tasks[DELETE].done(1, "again"))
		w.expect({
			"=> false",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama daemon ready",
			"menu_llm.ollama / Ollama deletion menu refresh",
			"menu_llm.ollama / Ollama model deletion caller",
			"menu_llm.ollama / Ollama readiness probe completion",
			"menu_llm.ollama / Ollama readiness probe construction",
			"menu_llm.ollama / Ollama readiness probe start",
			"menu_llm.ollama / Ollama readiness waiter freshness check",
		})
	end)
end

local function deletes_without_a_menu_or_a_caller()
	World.run(nil, function(w)
		w.manager.delete_model("a:1")
		w.probe.done(0, '{"version":"1"}')
		w.skip()
		w.returned(w.tasks[DELETE].done(0, ""))
		w.idle()
		w.expect({
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama model deletion terminal'",
			"notify ollama.deleted_title | ollama.model_deleted(a:1) | success",
			"info: Ollama model a:1 deleted successfully.",
			"=> true",
			"idle: true",
		})
	end)
end

local function answers_a_caller_once_with_a_failure()
	World.run(nil, function(w)
		w.returned(w.manager.delete_model("", w.callback("on_done")))
		w.returned(w.manager.delete_model(nil, w.callback("on_done")))
		w.returned(w.manager.delete_model(nil))
		w.expect({
			"on_done(false)",
			"=> false",
			"on_done(false)",
			"=> false",
			"=> false",
		})
	end)
end

local function logs_the_output_of_a_failed()
	with_ready(nil, function(w)
		w.skip()
		w.returned(w.tasks[DELETE].done(3, "no such model"))
		w.idle()
		w.expect({
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama model deletion terminal'",
			"on_done(false)",
			"error: Ollama could not delete a:1 (exit 3): no such model",
			"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_failed) | error",
			"=> false",
			"idle: true",
		})
	end)
end

local function keeps_a_raising_caller_or_menu()
	World.run(nil, function(w)
		w.deps.update_menu = w.callback("update_menu", World.RAISE)
		w.manager.delete_model("a:1", w.callback("on_done", World.RAISE))
		w.probe.done(0, '{"version":"1"}')
		w.skip()
		w.returned(w.tasks[DELETE].done(0, ""))
		w.expect({
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama model deletion terminal'",
			"on_done(true)",
			"callback 'Ollama model deletion caller' raised: scripted failure [traceback].",
			"notify ollama.deleted_title | ollama.model_deleted(a:1) | success",
			"update_menu()",
			"callback 'Ollama deletion menu refresh' raised: scripted failure [traceback].",
			"info: Ollama model a:1 deleted successfully.",
			"=> true",
		})
	end)
end

helpers.describe("Ollama manager: model deletion", function()
	helpers.it("probes Ollama, removes the model, then tells the user, the menu and the caller", probes_ollama_removes_the_model)
	helpers.it("deletes without a menu or a caller to tell", deletes_without_a_menu_or_a_caller)
	helpers.it("answers a caller once with a failure when there is no model to delete", answers_a_caller_once_with_a_failure)
	helpers.it("logs the output of a failed deletion and names a failure to the user", logs_the_output_of_a_failed)
	helpers.it("keeps a raising caller or menu from breaking the deletion", keeps_a_raising_caller_or_menu)
end)





-- =========================================
-- =========================================
-- ======= 2/ Model deletion timeout =======
-- =========================================
-- =========================================

local function stops_a_deletion_that_never()
	with_ready(nil, function(w)
		w.skip()
		w.returned(w.fire(w.timer))
		w.state(OWNER)
		w.expect({
			"-- timer fires",
			"warn: Ollama model a:1 deletion exceeded 90000 ms; stopping it.",
			"terminate 'Ollama model delete'",
			"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_timeout) | error",
			"=> true",
			"state of 'Ollama model deletion': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=true, termination_accepted=true}",
		})
		w.returned(w.timer.fn())
		w.expect({
			"=> false",
		})
		w.returned(w.tasks[DELETE].done(15, ""))
		w.idle()
		w.expect({
			"settle child -> true",
			"finish 'Ollama model deletion terminal'",
			"on_done(false)",
			"=> false",
			"idle: true",
		})
		w.returned(w.timer.fn())
		w.expect({
			"=> false",
		})
	end)
end

local function names_the_refused_stop_of_a_timed()
	with_ready({ [DELETE .. ".terminate"] = false }, function(w)
		w.skip()
		w.returned(w.fire(w.timer))
		w.expect({
			"-- timer fires",
			"warn: Ollama model a:1 deletion exceeded 90000 ms; stopping it.",
			"terminate 'Ollama model delete'",
			"error: Ollama model deletion timeout termination refused; exact handle retained: false.",
			"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_timeout) | error",
			"=> true",
		})
	end)
end

local function stops_an_ended_deletion_without()
	with_ready(nil, function(w)
		w.operation.finish(nil, "test revocation")
		w.skip()
		w.returned(w.fire(w.timer))
		w.expect({
			"-- timer fires",
			"warn: Ollama model a:1 deletion exceeded 90000 ms; stopping it.",
			"terminate 'Ollama model delete'",
			"=> true",
		})
	end)
end

local function reports_a_timeout_that_could()
	with_ready({ ["timer.cancel"] = false }, function(w)
		w.skip()
		w.returned(w.tasks[DELETE].done(0, ""))
		w.returned(w.timer.fn())
		w.expect({
			"timer cancel",
			"error: Ollama model deletion timeout refused cancellation: false.",
			"settle child -> true",
			"finish 'Ollama model deletion terminal'",
			"on_done(true)",
			"notify ollama.deleted_title | ollama.model_deleted(a:1) | success",
			"update_menu()",
			"info: Ollama model a:1 deleted successfully.",
			"=> true",
			"=> false",
		})
	end)
	with_ready({ ["timer.cancel"] = World.RAISE }, function(w)
		w.skip()
		w.tasks[DELETE].done(0, "")
		w.expect({
			"timer cancel",
			"error: Ollama model deletion timeout refused cancellation: scripted failure [traceback].",
			"settle child -> true",
			"finish 'Ollama model deletion terminal'",
			"on_done(true)",
			"notify ollama.deleted_title | ollama.model_deleted(a:1) | success",
			"update_menu()",
			"info: Ollama model a:1 deleted successfully.",
		})
	end)
end

--- Runs one deletion whose timeout cannot be armed.
local function unarmed(modes, expected)
	with_ready(modes, function(w)
		w.idle()
		w.state(OWNER)
		w.expect(expected)
	end)
end

local function refuses_to_run_a_deletion()
	unarmed({ ["timer.after"] = function(handle) return handle, false end }, {
		"settle child -> true",
		"task 'Ollama model delete': /opt/ollama {rm, a:1}",
		"adopt 'Ollama model deletion'",
		"start 'Ollama model delete' as 'Ollama model delete'",
		"timing llm.ollama_delete_timeout_ms",
		"timer after 90.0 s",
		"error: Ollama model deletion timeout could not be armed: table.",
		"timer cancel",
		"terminate 'Ollama model delete'",
		"finish 'Ollama model deletion timeout refusal'",
		"on_done(false)",
		"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_start) | error",
		"=> false",
		"idle: false",
		"state of 'Ollama model deletion': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=true, termination_accepted=true}",
	})
	unarmed({ ["timer.after"] = function() return nil, true end }, {
		"settle child -> true",
		"task 'Ollama model delete': /opt/ollama {rm, a:1}",
		"adopt 'Ollama model deletion'",
		"start 'Ollama model delete' as 'Ollama model delete'",
		"timing llm.ollama_delete_timeout_ms",
		"timer after 90.0 s",
		"error: Ollama model deletion timeout could not be armed: nil.",
		"terminate 'Ollama model delete'",
		"finish 'Ollama model deletion timeout refusal'",
		"on_done(false)",
		"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_start) | error",
		"=> false",
		"idle: false",
		"state of 'Ollama model deletion': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=true, termination_accepted=true}",
	})
	unarmed({ ["timer.after"] = World.RAISE, [DELETE .. ".terminate"] = false }, {
		"settle child -> true",
		"task 'Ollama model delete': /opt/ollama {rm, a:1}",
		"adopt 'Ollama model deletion'",
		"start 'Ollama model delete' as 'Ollama model delete'",
		"timing llm.ollama_delete_timeout_ms",
		"timer after 90.0 s",
		"error: Ollama model deletion timeout could not be armed: scripted failure [traceback].",
		"terminate 'Ollama model delete'",
		"error: Ollama model deletion timeout refusal termination refused; exact handle retained: false.",
		"finish 'Ollama model deletion timeout refusal'",
		"on_done(false)",
		"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_start) | error",
		"=> false",
		"idle: false",
		"state of 'Ollama model deletion': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=true, termination_accepted=false}",
	})
	unarmed({ timing = World.RAISE }, {
		"settle child -> true",
		"task 'Ollama model delete': /opt/ollama {rm, a:1}",
		"adopt 'Ollama model deletion'",
		"start 'Ollama model delete' as 'Ollama model delete'",
		"timing llm.ollama_delete_timeout_ms",
		"error: Ollama model deletion timeout could not be armed: scripted failure [traceback].",
		"terminate 'Ollama model delete'",
		"finish 'Ollama model deletion timeout refusal'",
		"on_done(false)",
		"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_start) | error",
		"=> false",
		"idle: false",
		"state of 'Ollama model deletion': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=true, termination_accepted=true}",
	})
end

local function settles_a_deletion_that_ended()
	local modes = {
		["timer.after"] = function(handle) return handle, false end,
		[DELETE .. ".start"] = function(task) task.done(0, ""); return true end,
	}
	unarmed(modes, {
		"settle child -> true",
		"task 'Ollama model delete': /opt/ollama {rm, a:1}",
		"adopt 'Ollama model deletion'",
		"start 'Ollama model delete' as 'Ollama model delete'",
		"timing llm.ollama_delete_timeout_ms",
		"timer after 90.0 s",
		"error: Ollama model deletion timeout could not be armed: table.",
		"timer cancel",
		"terminate 'Ollama model delete'",
		"settle child -> true",
		"finish 'Ollama model deletion terminal'",
		"on_done(false)",
		"finish 'Ollama model deletion timeout refusal'",
		"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_start) | error",
		"=> false",
		"idle: true",
		"state of 'Ollama model deletion': {authorized=false, dispatching=false, requirement_registered=false, settled=true, start_committed=true, termination_accepted=true}",
	})
end

local function takes_the_timeout_from_the_timing()
	with_ready({ timing = 2500 }, function(w)
		w.fire(w.timer)
		w.expect({
			"settle child -> true",
			"task 'Ollama model delete': /opt/ollama {rm, a:1}",
			"adopt 'Ollama model deletion'",
			"start 'Ollama model delete' as 'Ollama model delete'",
			"timing llm.ollama_delete_timeout_ms",
			"timer after 2.5 s",
			"=> true",
			"-- timer fires",
			"warn: Ollama model a:1 deletion exceeded 2500 ms; stopping it.",
			"terminate 'Ollama model delete'",
			"notify ollama.delete_fail_title | ollama.delete_error(a:1, ollama.delete_reason_timeout) | error",
		})
	end)
end

helpers.describe("Ollama manager: model deletion timeout", function()
	helpers.it("stops a deletion that never ends and tells the user why", stops_a_deletion_that_never)
	helpers.it("names the refused stop of a timed-out deletion", names_the_refused_stop_of_a_timed)
	helpers.it("stops an ended deletion without a second notice", stops_an_ended_deletion_without)
	helpers.it("reports a timeout that could not be cancelled and still ends the deletion", reports_a_timeout_that_could)
	helpers.it("refuses to run a deletion without its timeout", refuses_to_run_a_deletion)
	helpers.it("settles a deletion that ended before its refused timeout", settles_a_deletion_that_ended)
	helpers.it("takes the timeout from the timing registry, in milliseconds", takes_the_timeout_from_the_timing)
end)
