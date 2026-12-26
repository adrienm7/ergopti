--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_damaged_layer.lua

--- ==============================================================================
--- MODULE: Ollama Manager Damaged Download Tests
--- DESCRIPTION:
--- Pins the single automatic retry of a damaged layer and the owner kept until
--- it is settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local PULL = "Ollama model pull"
local DAMAGED = "OLLAMA_PULL_ERROR digest_mismatch"

local with_failed = Runs.failed
local first_state = Runs.first_state





-- ===================================
-- ===================================
-- ======= 1/ Damaged download =======
-- ===================================
-- ===================================

local function downloads_a_damaged_layer_once()
	local opts = { custom = 3 }
	with_failed({ keep_running = true, opts = opts }, function(w)
		w.returned(w.pull_task.done(1, DAMAGED, ""))
		first_state(w)
		w.slots()
		w.idle()
		w.expect({
			"receipt.retire(<Ollama model pull>, 1)",
			"admission.push()",
			"admission.finish(1)",
			"for_pull(digest_mismatch)",
			"error: The Ollama pull of Model failed (code 1): OLLAMA_PULL_ERROR digest_mismatch after nil.",
			"timer after 0.05 s",
			"timer observed",
			"warn: The Ollama pull of Model failed its digest check; Ollama removed the layer, so it is pulled once more.",
			"=> true",
			"state of 'first download': {authorized=true, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=true, retry_awaiting_delivery=true, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=true, retry_started=false, settled=false, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
			"slots: {}",
			"idle: true",
		})
		w.returned(w.fire(w.timer))
		w.expect({
			"-- timer fires",
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
			"adopt 'Ollama requirement pull'",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"settle pull owner: false",
			"=> true",
		})
		helpers.assert_eq(opts.digest_mismatch_retried, nil, "the caller's options stay its own")
		w.returned(w.tasks[PULL].done(1, DAMAGED, ""))
		w.idle()
		w.expect({
			"receipt.retire(<Ollama model pull>, 1)",
			"admission.push()",
			"admission.finish(1)",
			"for_pull(digest_mismatch)",
			"error: The Ollama pull of Model failed (code 1): OLLAMA_PULL_ERROR digest_mismatch after nil.",
			"notify ollama.fail_title | ollama.digest_mismatch(Model) | error",
			"window.complete(false, Model, nil)",
			"cancel(process_failed)",
			"settle pull owner: true",
			"=> false",
			"idle: true",
		})
	end)
end

local function retries_a_damaged_layer_without()
	World.run({ binary = { path = "/opt/ollama", source = "homebrew" } }, function(w)
		w.pull()
		w.skip()
		w.returned(w.pull_task.done(1, DAMAGED, ""))
		w.slots()
		w.idle()
		w.expect({
			"receipt.retire(<Ollama model pull>, 1)",
			"admission.push()",
			"admission.finish(1)",
			"for_pull(digest_mismatch)",
			"error: The Ollama pull of Model failed (code 1): OLLAMA_PULL_ERROR digest_mismatch after nil.",
			"timer after 0.05 s",
			"timer observed",
			"warn: The Ollama pull of Model failed its digest check; Ollama removed the layer, so it is pulled once more.",
			"=> true",
			"slots: {}",
			"idle: true",
		})
	end)
end

local function names_a_damaged_download_whose()
	with_failed({ keep_running = true, modes = { ["timer.after"] = World.RAISE } }, function(w)
		w.returned(w.pull_task.done(1, DAMAGED, ""))
		w.idle()
		w.expect({
			"receipt.retire(<Ollama model pull>, 1)",
			"admission.push()",
			"admission.finish(1)",
			"for_pull(digest_mismatch)",
			"error: The Ollama pull of Model failed (code 1): OLLAMA_PULL_ERROR digest_mismatch after nil.",
			"timer after 0.05 s",
			"callback 'Ollama pull retry timer' raised: scripted failure [traceback].",
			"error: The Ollama pull of Model failed its digest check and its single retry could not start.",
			"notify ollama.fail_title | ollama.digest_mismatch(Model) | error",
			"window.complete(false, Model, nil)",
			"cancel(process_failed)",
			"settle pull owner: true",
			"=> false",
			"idle: true",
		})
	end)
end

local function names_a_damaged_download_that_was()
	with_failed({ keep_running = true, opts = { digest_mismatch_retried = true } }, function(w)
		w.returned(w.pull_task.done(1, DAMAGED, ""))
		w.expect({
			"receipt.retire(<Ollama model pull>, 1)",
			"admission.push()",
			"admission.finish(1)",
			"for_pull(digest_mismatch)",
			"error: The Ollama pull of Model failed (code 1): OLLAMA_PULL_ERROR digest_mismatch after nil.",
			"notify ollama.fail_title | ollama.digest_mismatch(Model) | error",
			"window.complete(false, Model, nil)",
			"cancel(process_failed)",
			"settle pull owner: true",
			"=> false",
		})
	end)
	with_failed({ keep_running = true, opts = { digest_mismatch_retried = "yes" } }, function(w)
		w.returned(w.pull_task.done(1, DAMAGED, ""))
		w.expect({
			"receipt.retire(<Ollama model pull>, 1)",
			"admission.push()",
			"admission.finish(1)",
			"for_pull(digest_mismatch)",
			"error: The Ollama pull of Model failed (code 1): OLLAMA_PULL_ERROR digest_mismatch after nil.",
			"timer after 0.05 s",
			"timer observed",
			"warn: The Ollama pull of Model failed its digest check; Ollama removed the layer, so it is pulled once more.",
			"=> true",
		})
	end)
end

local function keeps_the_owner_of_the_first()
	with_failed({ keep_running = true, modes = { ["timer.cancel"] = false } }, function(w)
		w.pull_task.done(1, DAMAGED, "")
		w.skip()
		w.returned(w.pause())
		first_state(w)
		w.returned(w.pause())
		w.expect({
			"timer cancel",
			"error: Ollama pull retry cancellation refused; exact timer retained.",
			"=> false",
			"state of 'first download': {authorized=false, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=true, retry_started=false, settled=false, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
			"timer cancel",
			"error: Ollama pull retry cancellation refused; exact timer retained.",
			"=> false",
		})
		w.settle_timer(w.timer)
		first_state(w)
		w.returned(w.pause())
		w.expect({
			"settle pull owner: true",
			"state of 'first download': {authorized=false, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=true, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
			"=> true",
		})
	end)
end

local function observes_a_refused_timer_stop()
	local modes = { ["timer.cancel"] = World.RAISE, ["timer.onSettled"] = false }
	with_failed({ keep_running = true, modes = modes }, function(w)
		w.pull_task.done(1, DAMAGED, "")
		w.skip()
		w.returned(w.pause())
		w.modes["timer.onSettled"] = World.RAISE
		w.returned(w.pause())
		w.modes["timer.onSettled"] = nil
		w.returned(w.pause())
		w.settle_timer(w.timer)
		w.returned(w.pause())
		w.expect({
			"timer cancel",
			"callback 'Ollama pull retry cancellation' raised: scripted failure [traceback].",
			"timer observed",
			"error: Ollama pull retry cancellation refused; exact timer retained.",
			"=> false",
			"timer cancel",
			"callback 'Ollama pull retry cancellation' raised: scripted failure [traceback].",
			"timer observed",
			"callback 'Ollama pull retry settlement observation' raised: scripted failure [traceback].",
			"error: Ollama pull retry cancellation refused; exact timer retained.",
			"=> false",
			"timer cancel",
			"callback 'Ollama pull retry cancellation' raised: scripted failure [traceback].",
			"timer observed",
			"error: Ollama pull retry cancellation refused; exact timer retained.",
			"=> false",
			"settle pull owner: true",
			"=> true",
		})
	end)
end

local function settles_the_pause_of_a_waiting()
	with_failed({ keep_running = true }, function(w)
		w.pull_task.done(1, DAMAGED, "")
		w.skip()
		w.returned(w.pause())
		first_state(w)
		w.expect({
			"timer cancel",
			"settle pull owner: true",
			"=> true",
			"state of 'first download': {authorized=false, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=true, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
		})
	end)
end

local function abandons_the_retry_when_the_check()
	with_failed({ keep_running = true }, function(w)
		w.modes["timer.after"] = function(handle)
			w.returned(w.pause())
			first_state(w)
			return handle, true
		end
		w.returned(w.pull_task.done(1, DAMAGED, ""))
		first_state(w)
		w.idle()
		w.expect({
			"receipt.retire(<Ollama model pull>, 1)",
			"admission.push()",
			"admission.finish(1)",
			"for_pull(digest_mismatch)",
			"error: The Ollama pull of Model failed (code 1): OLLAMA_PULL_ERROR digest_mismatch after nil.",
			"timer after 0.05 s",
			"=> false",
			"state of 'first download': {authorized=false, callback_status=1, cancel_requested=false, completion_dispatching=true, completion_seen=true, receipt_joining=false, requirement_registered=true, retry_acquiring=true, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=true, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
			"timer observed",
			"timer cancel",
			"error: The Ollama pull of Model failed its digest check and its single retry could not start.",
			"notify ollama.fail_title | ollama.digest_mismatch(Model) | error",
			"window.complete(false, Model, nil)",
			"cancel(process_failed)",
			"settle pull owner: true",
			"=> false",
			"state of 'first download': {authorized=false, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=true, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
			"idle: true",
		})
	end)
end

local function releases_the_first_download_once_the_second_starts()
	with_failed({ keep_running = true, modes = { ["timer.onSettled"] = false } }, function(w)
		w.pull_task.done(1, DAMAGED, "")
		w.skip()
		w.returned(w.fire(w.timer))
		w.expect({
			"-- timer fires",
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
			"adopt 'Ollama requirement pull'",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"settle pull owner: false",
			"=> true",
		})
		w.tasks["Ollama model pull"].done(0, "", "")
		w.skip()
		w.http.respond({ status = 200 })
		w.expect({
			"notify ollama.model_installed_title | ollama.model_ready(Model) | success",
			"success()",
		})
	end)
end

--- Fires the retry of a damaged download after one change.
--- @param change function Receives the world and the freshness of its caller.
--- @param expected table Ordered lines.
local function changed_before_the_retry(change, expected)
	local fresh = Runs.freshness()
	with_failed({ keep_running = true, opts = { is_current = fresh.is_current } }, function(w)
		w.pull_task.done(1, DAMAGED, "")
		w.skip()
		change(w, fresh)
		w.returned(w.fire(w.timer))
		w.expect(expected)
	end)
end

local function releases_the_first_download_when_no_second_starts()
	changed_before_the_retry(function(w) w.window.session = 9 end, {
		"-- timer fires",
		"debug: Discarding stale Ollama presentation updates (session=1).",
		"settle pull owner: true",
		"=> false",
	})
	changed_before_the_retry(function(_, fresh) fresh.left = 0 end, {
		"-- timer fires",
		"cancel(stale)",
		"settle pull owner: true",
		"=> false",
	})
	changed_before_the_retry(function(w) w.binary = { err = "gone" } end, {
		"-- timer fires",
		"error: Cannot pull a model because Ollama executable resolution failed: gone",
		"notify ollama.fail_title | ollama.download_error(Model) | error",
		"cancel(binary_unavailable)",
		"settle pull owner: true",
		"=> false",
	})
end

local function settles_a_pause_whose_timer_stops_unobserved()
	with_failed({ keep_running = true, modes = { ["timer.onSettled"] = false } }, function(w)
		w.pull_task.done(1, DAMAGED, "")
		w.skip()
		w.returned(w.pause())
		w.expect({
			"timer cancel",
			"settle pull owner: true",
			"=> true",
		})
	end)
end

helpers.describe("Ollama manager: damaged download", function()
	helpers.it("downloads a damaged layer once more, then gives up", downloads_a_damaged_layer_once)
	helpers.it("retries a damaged layer without any option", retries_a_damaged_layer_without)
	helpers.it("names a damaged download whose retry could not start", names_a_damaged_download_whose)
	helpers.it("names a damaged download that was already retried by its caller", names_a_damaged_download_that_was)
	helpers.it("keeps the owner of the first download until its waiting retry is settled", keeps_the_owner_of_the_first)
	helpers.it("observes a refused timer stop again when the observation was refused", observes_a_refused_timer_stop)
	helpers.it("settles the pause of a waiting retry at once when its timer stops", settles_the_pause_of_a_waiting)
	helpers.it("abandons the retry when the check is paused while its timer is armed", abandons_the_retry_when_the_check)
	helpers.it("releases the first download once the second one starts",
		releases_the_first_download_once_the_second_starts)
	helpers.it("releases the first download when no second one starts",
		releases_the_first_download_when_no_second_starts)
	helpers.it("settles a pause whose timer stops without telling its observers",
		settles_a_pause_whose_timer_stops_unobserved)
end)
