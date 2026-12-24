--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_retry.lua

--- ==============================================================================
--- MODULE: Ollama Manager Download Retry Tests
--- DESCRIPTION:
--- Pins the retry button of a failed download and the timer that starts the
--- second attempt.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama_world")

local PULL = "Ollama model pull"

local with_failed = Runs.failed
local first_state = Runs.first_state





-- ========================================
-- ========================================
-- ======= 1/ Download retry button =======
-- ========================================
-- ========================================

local function starts_the_same_download_again()
	with_failed(nil, function(w)
		w.returned(w.retry())
		first_state(w)
		w.expect({
			"timer after 0.05 s",
			"timer observed",
			"=> true",
			"state of 'first download': {authorized=true, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=true, retry_awaiting_delivery=true, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=true, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
		})
		w.returned(w.retry())
		w.expect({
			"=> false",
		})
		w.returned(w.fire(w.timer))
		first_state(w)
		w.slots()
		w.expect({
			"-- timer fires",
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
			"adopt 'Ollama requirement pull'",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"=> true",
			"state of 'first download': {authorized=true, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=true, retry_requested=true, retry_started=true, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
			"slots: {ollama_pull=<Ollama model pull>}",
		})
		w.returned(w.timer.fn())
		w.returned(w.retry())
		w.expect({
			"=> false",
			"debug: Discarding stale Ollama presentation updates (session=1).",
			"=> false",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama progress prior session",
			"menu_llm.ollama / Ollama progress session",
			"menu_llm.ollama / Ollama progress session acquisition",
			"menu_llm.ollama / Ollama progress show",
			"menu_llm.ollama / Ollama progress visibility",
			"menu_llm.ollama / Ollama pull cancellation",
			"menu_llm.ollama / Ollama pull freshness check",
			"menu_llm.ollama / Ollama pull retry settlement observation",
			"menu_llm.ollama / Ollama pull retry timer",
		})
	end)
end

local function retries_nothing_while_the_download()
	with_failed({ keep_running = true }, function(w)
		w.returned(w.retry())
		w.pull_task.done(1, "", "")
		w.skip()
		w.deps.active_tasks.ollama_pull = { world_name = "other" }
		w.returned(w.retry())
		w.expect({
			"=> false",
		})
	end)
end

local function retries_without_the_shared_slots()
	with_failed(nil, function(w)
		w.deps.active_tasks = nil
		w.returned(w.retry())
		w.expect({
			"timer after 0.05 s",
			"timer observed",
			"=> true",
		})
	end)
end

local function retries_nothing_for_a_window()
	local current = true
	with_failed({ opts = { is_current = function() return current end } }, function(w)
		w.window.session = 9
		w.returned(w.retry())
		w.window.session = 1
		current = false
		w.returned(w.retry())
		w.expect({
			"debug: Discarding stale Ollama presentation updates (session=1).",
			"=> false",
			"=> false",
		})
	end)
end

local function does_not_retry_a_download()
	with_failed({ keep_running = true }, function(w)
		w.window.options.on_cancel()
		w.pull_task.done(15, "", "")
		w.skip()
		w.returned(w.retry())
		w.expect({
			"=> false",
		})
	end)
end

helpers.describe("Ollama manager: download retry button", function()
	helpers.it("starts the same download again a moment later", starts_the_same_download_again)
	helpers.it("retries nothing while the download runs, or while another one does", retries_nothing_while_the_download)
	helpers.it("retries without the shared slots of the menu", retries_without_the_shared_slots)
	helpers.it("retries nothing for a window another operation owns, or a caller that left", retries_nothing_for_a_window)
	helpers.it("does not retry a download the user cancelled", does_not_retry_a_download)
end)





-- =======================================
-- =======================================
-- ======= 2/ Download retry timer =======
-- =======================================
-- =======================================

--- Asks for a retry whose timer is not armed.
local function unarmed(modes, expected)
	with_failed({ modes = modes }, function(w)
		w.returned(w.retry())
		first_state(w)
		w.idle()
		w.expect(expected)
	end)
end

local function gives_up_a_retry_whose()
	unarmed({ ["timer.after"] = function(handle) return handle, false end }, {
		"timer after 0.05 s",
		"timer observed",
		"timer cancel",
		"=> false",
		"state of 'first download': {authorized=true, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
		"idle: true",
	})
	unarmed({ ["timer.after"] = function(handle) handle.timer = nil; return handle, true end }, {
		"timer after 0.05 s",
		"=> false",
		"state of 'first download': {authorized=true, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
		"idle: true",
	})
	unarmed({ ["timer.after"] = function() return nil, true end }, {
		"timer after 0.05 s",
		"=> false",
		"state of 'first download': {authorized=true, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
		"idle: true",
	})
	unarmed({ ["timer.after"] = World.RAISE }, {
		"timer after 0.05 s",
		"callback 'Ollama pull retry timer' raised: scripted failure [traceback].",
		"=> false",
		"state of 'first download': {authorized=true, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
		"idle: true",
	})
end

local function offers_the_retry_again_after()
	with_failed({ modes = { ["timer.after"] = World.RAISE } }, function(w)
		w.retry()
		w.skip()
		w.modes["timer.after"] = nil
		w.returned(w.retry())
		w.expect({
			"timer after 0.05 s",
			"timer observed",
			"=> true",
		})
	end)
end

local function does_not_start_from_a_timer()
	local early
	local modes = { ["timer.after"] = function(handle) early = handle.fn(); return handle, true end }
	with_failed({ modes = modes }, function(w)
		w.returned(w.retry())
		helpers.assert_eq(early, false, "the early delivery")
		first_state(w)
		w.expect({
			"timer after 0.05 s",
			"timer observed",
			"=> true",
			"state of 'first download': {authorized=true, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=true, retry_awaiting_delivery=true, retry_cancel_requested=false, retry_delivery_seen=true, retry_requested=true, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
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
			"=> false",
		})
	end)
end

local function starts_once_a_stuck_timer()
	with_failed(nil, function(w)
		w.retry()
		w.skip()
		w.returned(w.fire(w.timer, true))
		first_state(w)
		w.expect({
			"-- timer fires",
			"=> false",
			"state of 'first download': {authorized=true, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=true, retry_awaiting_delivery=true, retry_cancel_requested=false, retry_delivery_seen=true, retry_requested=true, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
		})
		w.settle_timer(w.timer)
		w.expect({
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
			"adopt 'Ollama requirement pull'",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
		})
		w.returned(w.timer.fn())
		w.expect({
			"=> false",
		})
	end)
end

local function starts_nothing_when_the_window()
	with_failed(nil, function(w)
		w.retry()
		w.window.session = 9
		w.skip()
		w.returned(w.fire(w.timer))
		w.expect({
			"-- timer fires",
			"debug: Discarding stale Ollama presentation updates (session=1).",
			"=> false",
		})
	end)
end

local function starts_nothing_when_the_caller()
	local current = true
	with_failed({ opts = { is_current = function() return current end } }, function(w)
		w.retry()
		current = false
		w.skip()
		w.returned(w.fire(w.timer))
		first_state(w)
		w.expect({
			"-- timer fires",
			"=> false",
			"state of 'first download': {authorized=true, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=true, retry_requested=true, retry_started=true, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
		})
	end)
end

local function abandons_a_retry_whose_caller()
	local current = true
	with_failed({ opts = { is_current = function() return current end } }, function(w)
		w.modes["timer.after"] = function(handle) current = false; return handle, true end
		w.returned(w.retry())
		first_state(w)
		w.expect({
			"timer after 0.05 s",
			"timer observed",
			"timer cancel",
			"=> false",
			"state of 'first download': {authorized=true, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
		})
	end)
end

local function reports_a_retry_whose_download()
	with_failed(nil, function(w)
		w.retry()
		w.modes[PULL .. ".create"] = World.NIL
		w.skip()
		w.returned(w.fire(w.timer))
		w.expect({
			"-- timer fires",
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/ollama' pull 'tag'} (five arguments)",
			"window.complete(false, Model, nil)",
			"cancel(task_construction_failed)",
			"=> false",
		})
	end)
end

local function cancels_the_waiting_retry_when_the_check()
	with_failed(nil, function(w)
		w.retry()
		w.skip()
		w.returned(w.pause())
		first_state(w)
		w.returned(w.timer.fn())
		w.expect({
			"timer cancel",
			"=> true",
			"state of 'first download': {authorized=false, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=true, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
			"=> false",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama progress prior session",
			"menu_llm.ollama / Ollama progress session",
			"menu_llm.ollama / Ollama progress session acquisition",
			"menu_llm.ollama / Ollama progress show",
			"menu_llm.ollama / Ollama progress visibility",
			"menu_llm.ollama / Ollama pull cancellation",
			"menu_llm.ollama / Ollama pull freshness check",
			"menu_llm.ollama / Ollama pull retry cancellation",
			"menu_llm.ollama / Ollama pull retry settlement observation",
			"menu_llm.ollama / Ollama pull retry timer",
		})
	end)
end

local function retries_once_only_after_a_refused_second_download()
	with_failed(nil, function(w)
		w.retry()
		w.binary = { err = "gone" }
		w.fire(w.timer)
		w.skip()
		w.returned(w.retry())
		w.expect({
			"=> false",
		})
	end)
end

local function forgets_the_early_end_of_a_refused_timer()
	local modes = { ["timer.after"] = function(handle) handle.fn(); return handle, false end }
	with_failed({ modes = modes }, function(w)
		w.retry()
		w.modes["timer.after"] = nil
		w.skip()
		w.returned(w.retry())
		first_state(w)
		w.expect({
			"timer after 0.05 s",
			"timer observed",
			"=> true",
			"state of 'first download': {authorized=true, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=true, retry_awaiting_delivery=true, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=true, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
		})
	end)
end

local function forgets_the_cancellation_of_an_abandoned_timer()
	with_failed(nil, function(w)
		w.modes["timer.after"] = function(handle) w.pause(); return handle, true end
		w.retry()
		w.modes["timer.after"] = nil
		w.skip()
		w.returned(w.retry())
		first_state(w)
		w.expect({
			"timer after 0.05 s",
			"timer observed",
			"timer cancel",
			"=> false",
			"state of 'first download': {authorized=false, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=1}",
		})
	end)
end

helpers.describe("Ollama manager: download retry timer", function()
	helpers.it("gives up a retry whose timer was not armed", gives_up_a_retry_whose)
	helpers.it("offers the retry again after one that could not be armed", offers_the_retry_again_after)
	helpers.it("does not start from a timer that fired while it was being armed", does_not_start_from_a_timer)
	helpers.it("starts once a stuck timer is gone", starts_once_a_stuck_timer)
	helpers.it("starts nothing when the window changed hands before the timer fired", starts_nothing_when_the_window)
	helpers.it("starts nothing when the caller left before the timer fired", starts_nothing_when_the_caller)
	helpers.it("abandons a retry whose caller left while its timer was armed", abandons_a_retry_whose_caller)
	helpers.it("reports a retry whose download was refused", reports_a_retry_whose_download)
	helpers.it("cancels the waiting retry when the check is paused", cancels_the_waiting_retry_when_the_check)
	helpers.it("retries once only, even when the second download was refused",
		retries_once_only_after_a_refused_second_download)
	helpers.it("forgets a timer that ended while it was refused", forgets_the_early_end_of_a_refused_timer)
	helpers.it("forgets a timer that was cancelled while it was armed", forgets_the_cancellation_of_an_abandoned_timer)
end)
