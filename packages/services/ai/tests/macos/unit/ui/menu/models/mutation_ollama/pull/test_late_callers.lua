--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_late_callers.lua

--- ==============================================================================
--- MODULE: Ollama Manager Late Download Caller Tests
--- DESCRIPTION:
--- Pins what a download tells a caller that left in the middle of a step, a
--- caller with only part of the callbacks, and a slot that changed hands.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local PULL = "Ollama model pull"
local MANAGED = { path = "/managed/ollama", source = "native_managed" }

local freshness = Runs.freshness
local over_binary = Runs.over_binary
local showing = Runs.showing





-- ==================================
-- ==================================
-- ======= 1/ Departed Caller =======
-- ==================================
-- ==================================

local function answers_stale_after_the_model_loaded()
	local fresh = freshness()
	showing(nil, function(w)
		w.pull_task.done(0, "", "")
		w.skip()
		fresh.left = 1
		w.http.respond({ status = 200 })
		w.expect({
			"notify ollama.model_installed_title | ollama.model_ready(Model) | success",
			"cancel(stale)",
		})
	end, { is_current = fresh.is_current })
end

local function judges_no_answer_for_a_departed_caller()
	local fresh = freshness()
	showing(nil, function(w)
		w.pull_task.done(0, "", "")
		w.skip()
		fresh.left = 0
		w.http.respond({ status = 500, body = "broken" })
		w.expect({
			"cancel(stale)",
		})
	end, { is_current = fresh.is_current })
end

local function cancels_a_finished_download_whose_caller_left_while_it_started()
	local fresh = freshness()
	local modes = { [PULL .. ".start"] = function(task)
		task.chunk(nil, "early", "")
		task.done(0, "", "")
		fresh.left = 0
		return true
	end }
	over_binary({ path = "/opt/ollama", source = "homebrew" }, modes, function(w)
		w.pull({ is_current = fresh.is_current })
		w.expect({
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"cancel(stale)",
			"terminate 'Ollama model pull'",
			"receipt.retire(<Ollama model pull>, 0)",
			"notify ollama.cancelled_title | ollama.download_cancelled | warning",
			"window.complete(false, Model, nil)",
			"=> false",
		})
	end)
end

local function rolls_back_a_managed_request_of_a_departed_caller()
	local fresh = freshness()
	over_binary(MANAGED, nil, function(w)
		w.modes[PULL .. ".create"] = function() fresh.left = 0; return true end
		w.pull({ is_current = fresh.is_current })
		w.slots()
		w.idle()
		w.expect({
			"receipt.handles(/managed/ollama)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"receipt.prepare_owned(tag, 11435, /native/python3)",
			"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
			"managed.bind_input(<Ollama model pull>)",
			"cancel(stale)",
			"managed.rollback()",
			"receipt.rollback(<Ollama model pull>, nil)",
			"window.complete(false, Model, nil)",
			"=> false",
			"slots: {}",
			"idle: true",
		})
	end)
end

helpers.describe("Ollama manager: departed download caller", function()
	helpers.it("answers stale to a caller that left after the model loaded", answers_stale_after_the_model_loaded)
	helpers.it("judges no load answer for a caller that left", judges_no_answer_for_a_departed_caller)
	helpers.it("cancels a download that ended while its caller left",
		cancels_a_finished_download_whose_caller_left_while_it_started)
	helpers.it("rolls back the managed request of a caller that left while its task was built",
		rolls_back_a_managed_request_of_a_departed_caller)
end)





-- =================================
-- =================================
-- ======= 2/ Partial Caller =======
-- =================================
-- =================================

local function needs_no_callback()
	World.run({ binary = { path = "/opt/ollama", source = "homebrew" } }, function(w)
		w.manager.pull_model("Model", "tag")
		w.skip()
		w.tasks[PULL].done(1, "", "boom")
		w.expect({
			"receipt.retire(<Ollama model pull>, 1)",
			"admission.push(boom)",
			"admission.finish(1)",
			"error: The Ollama pull of Model failed (code 1): boom.",
			"notify ollama.fail_title | ollama.download_error(Model) | error",
			"window.complete(false, Model, nil)",
		})
	end)
end

--- Ends one download owned by a lifecycle that lacks a method.
--- @param method string The only method it has, "settle" or "adopt".
--- @param expected table Ordered lines.
local function half_owned(method, expected)
	World.run({ binary = { path = "/opt/ollama", source = "homebrew" } }, function(w)
		w.pull({ _requirement_lifecycle = { [method] = w.callback(method) } })
		w.skip()
		w.pull_task.done(0, "", "")
		w.returned(w.http.respond(nil))
		w.returned(w.http.settled())
		w.expect(expected)
	end)
end

local function neither_settles_what_was_not_adopted_nor_needs_a_settlement()
	half_owned("settle", {
		"receipt.retire(<Ollama model pull>, 0)",
		"admission.push()",
		"admission.finish(0)",
		"window.complete(true, Model, nil)",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=Model, options={num_predict=1, thinking_budget=0}, stream=false, think=think:Model}",
		"http.onSettled()",
		"load_failed(nil, )",
		"error: The Ollama model Model was pulled but does not load: .",
		"cancel(model_load_failed)",
		"=> ",
		"=> true",
	})
	half_owned("adopt", {
		"receipt.retire(<Ollama model pull>, 0)",
		"admission.push()",
		"admission.finish(0)",
		"window.complete(true, Model, nil)",
		"adopt(<http>, <function>, Ollama requirement loadability HTTP)",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=Model, options={num_predict=1, thinking_budget=0}, stream=false, think=think:Model}",
		"http.onSettled()",
		"load_failed(nil, )",
		"error: The Ollama model Model was pulled but does not load: .",
		"cancel(model_load_failed)",
		"=> ",
		"=> true",
	})
end

local function reports_what_a_running_chunk_was_read_as()
	showing(nil, function(w)
		w.returned(w.pull_task.chunk(nil, "one", nil))
		w.expect({
			"admission.push()",
			"window.update(0, nil, nil, one)",
			"=> true",
		})
	end)
end

helpers.describe("Ollama manager: partial download caller", function()
	helpers.it("needs no callback to end a download", needs_no_callback)
	helpers.it("settles only what was adopted, and only where it can",
		neither_settles_what_was_not_adopted_nor_needs_a_settlement)
	helpers.it("goes on streaming after each chunk", reports_what_a_running_chunk_was_read_as)
end)





-- ============================
-- ============================
-- ======= 3/ Kept Slot =======
-- ============================
-- ============================

local function leaves_a_slot_that_changed_hands_alone()
	showing(nil, function(w)
		w.modes["receipt.retire"] = function()
			w.deps.active_tasks.ollama_pull = { world_name = "other" }
			return true
		end
		w.pull_task.done(15, "", "")
		w.slots()
		w.idle()
		w.expect({
			"receipt.retire(<Ollama model pull>, 15)",
			"admission.push()",
			"admission.finish(15)",
			"notify ollama.cancelled_title | ollama.download_cancelled | warning",
			"window.complete(false, Model, nil)",
			"cancel(terminated)",
			"slots: {ollama_pull=<other>}",
			"idle: true",
		})
	end)
end

local function reports_a_stop_that_answered_nothing()
	showing({ [PULL .. ".terminate"] = World.NIL }, function(w)
		w.returned(w.window.options.on_cancel())
		w.expect({
			"terminate 'Ollama model pull'",
			"error: Ollama pull cancellation was refused: nil.",
			"cancel(termination_refused)",
			"window.complete(false, Model, nil)",
			"=> false",
		})
	end)
end

local function finds_no_slot_without_the_shared_table()
	World.run(nil, function(w)
		w.deps.active_tasks = nil
		w.returned(w.manager.cleanup_pending_pull({}))
		w.expect({
			"=> false",
		})
	end)
end

--- Keeps an unsent managed request whose first rollback was refused.
local function with_unsent(callback)
	over_binary(MANAGED, { ["managed.bind_input"] = false, ["managed.rollback"] = false }, function(w)
		w.pull({ _requirement_lifecycle = w.lifecycle() })
		w.skip()
		function w.clean() return w.manager.cleanup_pending_pull(w.pull_task) end
		callback(w)
	end)
end

local function rolls_back_an_unsent_request_on_a_later_cleanup()
	with_unsent(function(w)
		w.returned(w.clean())
		w.modes[PULL .. ".isRunning"] = World.RAISE
		w.returned(w.clean())
		w.modes[PULL .. ".isRunning"] = nil
		w.expect({
			"managed.rollback()",
			"=> false",
			"error: Undispatched managed Ollama pull running-state probe raised: scripted failure [traceback].",
			"=> false",
		})
		w.modes["managed.rollback"] = function() w.returned(w.clean()); return true end
		w.returned(w.clean())
		w.slots()
		w.idle()
		w.expect({
			"managed.rollback()",
			"=> false",
			"receipt.rollback(<Ollama model pull>, nil)",
			"settle pull owner: true",
			"=> true",
			"slots: {}",
			"idle: true",
		})
	end)
end

helpers.describe("Ollama manager: download slot kept", function()
	helpers.it("leaves a slot that changed hands alone", leaves_a_slot_that_changed_hands_alone)
	helpers.it("reports a stop that answered nothing as refused", reports_a_stop_that_answered_nothing)
	helpers.it("finds nothing to clean up without the shared slots", finds_no_slot_without_the_shared_table)
	helpers.it("rolls back an unsent managed request on a later cleanup", rolls_back_an_unsent_request_on_a_later_cleanup)
end)
