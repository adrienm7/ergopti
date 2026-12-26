--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_managed_refusals.lua

--- ==============================================================================
--- MODULE: Ollama Manager Refused Managed Download Tests
--- DESCRIPTION:
--- Pins how the private request of a managed download is rolled back or kept.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local PULL = "Ollama model pull"
local OWNER = "Ollama requirement pull"
local PREPARATION = "Ollama managed pull preparation"
local MANAGED = { path = "/managed/ollama", source = "native_managed" }

local with_binary = Runs.over_binary





-- ===========================================
-- ===========================================
-- ======= 1/ Refused managed download =======
-- ===========================================
-- ===========================================

--- Starts one managed download over a refusal and records what is left.
local function refused(modes, expected)
	with_binary(MANAGED, modes, function(w)
		w.pull({ _requirement_lifecycle = w.lifecycle() })
		for _, label in ipairs({ OWNER, PREPARATION }) do
			if w.children[label] then w.state(label) end
		end
		w.slots()
		w.idle()
		w.expect(expected)
	end)
end

local function needs_the_native_interpreter()
	refused({ python = World.RAISE }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"window.complete(false, Model, nil)",
		"cancel(native_interpreter_unavailable)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	refused({ python = World.NIL }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"window.complete(false, Model, nil)",
		"cancel(native_interpreter_unavailable)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

local function rolls_back_a_preparation_that_is_not_ready()
	refused({ ["receipt.prepare_ready"] = false }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(tag, 11435, /native/python3)",
		"adopt 'Ollama managed pull preparation'",
		"managed.rollback()",
		"settle pull owner: false",
		"window.complete(false, Model, nil)",
		"cancel(managed_preparation_refused)",
		"=> false",
		"state of 'Ollama managed pull preparation': {authorized=false, cancel_requested=false, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_committed=false, task_settled=false, termination_accepted=false, ui_session=1}",
		"slots: {}",
		"idle: true",
	})
	refused({ ["receipt.prepare_handle"] = World.NIL }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(tag, 11435, /native/python3)",
		"window.complete(false, Model, nil)",
		"cancel(managed_preparation_refused)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	refused({ ["receipt.prepare_handle"] = World.RAISE }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(tag, 11435, /native/python3)",
		"window.complete(false, Model, nil)",
		"cancel(managed_preparation_refused)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
	refused({ [PULL .. ".create"] = World.RAISE }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(tag, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama managed pull preparation'",
		"managed.rollback()",
		"settle pull owner: false",
		"window.complete(false, Model, nil)",
		"cancel(task_construction_failed)",
		"=> false",
		"state of 'Ollama managed pull preparation': {authorized=false, cancel_requested=false, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_committed=false, task_settled=false, termination_accepted=false, ui_session=1}",
		"slots: {}",
		"idle: true",
	})
end

local function keeps_a_preparation_it_cannot()
	for _, refusal in ipairs({ false, World.RAISE }) do
		with_binary(MANAGED, { ["receipt.prepare_ready"] = false, ["managed.rollback"] = refusal }, function(w)
			w.pull({ _requirement_lifecycle = w.lifecycle() })
			w.state(PREPARATION)
			assert(w.deps.active_tasks.ollama_pull == w.children[PREPARATION],
				"the preparation itself holds the slot")
			w.idle()
			w.expect({
				"receipt.handles(/managed/ollama)",
				"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
				"window.update(0, nil, nil, ollama.downloading)",
				"receipt.prepare_owned(tag, 11435, /native/python3)",
				"adopt 'Ollama managed pull preparation'",
				"managed.rollback()",
				"window.complete(false, Model, nil)",
				"cancel(managed_preparation_refused)",
				"=> false",
				"state of 'Ollama managed pull preparation': {authorized=false, cancel_requested=false, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_committed=false, task_settled=false, termination_accepted=false, ui_session=1}",
				"idle: false",
			})
			w.returned(w.pauses[PREPARATION]())
			w.returned(w.manager.cleanup_pending_pull(w.children[PREPARATION]))
			w.expect({
				"managed.rollback()",
				"=> false",
				"managed.rollback()",
				"=> false",
			})
			w.modes["managed.rollback"] = nil
			w.returned(w.manager.cleanup_pending_pull(w.children[PREPARATION]))
			w.state(PREPARATION)
			w.slots()
			w.idle()
			w.expect({
				"managed.rollback()",
				"settle pull owner: false",
				"=> true",
				"state of 'Ollama managed pull preparation': {authorized=false, cancel_requested=false, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_committed=false, task_settled=false, termination_accepted=false, ui_session=1}",
				"slots: {}",
				"idle: true",
			})
		end)
	end
end

local function keeps_a_preparation_without_a_registry()
	with_binary(MANAGED, { ["receipt.prepare_ready"] = false }, function(w)
		w.pull()
		w.pull({ _requirement_lifecycle = {} })
		w.pull({ _requirement_lifecycle = w.lifecycle(false) })
		w.state(PREPARATION)
		w.slots()
		w.idle()
		w.expect({
			"receipt.handles(/managed/ollama)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"receipt.prepare_owned(tag, 11435, /native/python3)",
			"managed.rollback()",
			"window.complete(false, Model, nil)",
			"cancel(managed_preparation_refused)",
			"=> false",
			"receipt.handles(/managed/ollama)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"receipt.prepare_owned(tag, 11435, /native/python3)",
			"managed.rollback()",
			"window.complete(false, Model, nil)",
			"cancel(managed_preparation_refused)",
			"=> false",
			"receipt.handles(/managed/ollama)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"receipt.prepare_owned(tag, 11435, /native/python3)",
			"adopt 'Ollama managed pull preparation'",
			"managed.rollback()",
			"window.complete(false, Model, nil)",
			"cancel(managed_preparation_refused)",
			"=> false",
			"state of 'Ollama managed pull preparation': {authorized=false, cancel_requested=false, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_committed=false, task_settled=false, termination_accepted=false, ui_session=3}",
			"slots: {}",
			"idle: true",
		})
	end)
end

local function refuses_a_nested_rollback_of_the_same()
	local nested
	with_binary(MANAGED, { ["receipt.prepare_ready"] = false }, function(w)
		w.modes["managed.rollback"] = function()
			if nested == nil then
				nested = "running"
				nested = w.pauses[PREPARATION]()
			end
			return true
		end
		w.pull({ _requirement_lifecycle = w.lifecycle() })
		helpers.assert_eq(nested, false, "the nested rollback")
		w.expect({
			"receipt.handles(/managed/ollama)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"receipt.prepare_owned(tag, 11435, /native/python3)",
			"adopt 'Ollama managed pull preparation'",
			"managed.rollback()",
			"settle pull owner: false",
			"window.complete(false, Model, nil)",
			"cancel(managed_preparation_refused)",
			"=> false",
		})
	end)
end

local function rolls_back_a_request_the_task()
	refused({ ["managed.bind_input"] = false }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(tag, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"managed.rollback()",
		"receipt.rollback(<Ollama model pull>, nil)",
		"settle pull owner: true",
		"window.complete(false, Model, nil)",
		"cancel(managed_input_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_committed=false, task_settled=true, termination_accepted=false, ui_session=1}",
		"slots: {}",
		"idle: true",
	})
	refused({ ["managed.bind_input"] = World.RAISE }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(tag, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"managed.rollback()",
		"receipt.rollback(<Ollama model pull>, nil)",
		"settle pull owner: true",
		"window.complete(false, Model, nil)",
		"cancel(managed_input_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_committed=false, task_settled=true, termination_accepted=false, ui_session=1}",
		"slots: {}",
		"idle: true",
	})
end

local function keeps_the_slot_when_the_refused()
	refused({ ["managed.bind_input"] = false, ["managed.rollback"] = false }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(tag, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"managed.rollback()",
		"window.complete(false, Model, nil)",
		"cancel(managed_input_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_committed=false, task_settled=false, termination_accepted=false, ui_session=1}",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	refused({ ["managed.bind_input"] = false, ["managed.rollback"] = World.RAISE }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(tag, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"managed.rollback()",
		"window.complete(false, Model, nil)",
		"cancel(managed_input_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_committed=false, task_settled=false, termination_accepted=false, ui_session=1}",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	refused({ ["managed.bind_input"] = false, ["receipt.rollback"] = false }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(tag, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"managed.rollback()",
		"receipt.rollback(<Ollama model pull>, nil)",
		"error: Managed model pull retirement is pending (no reason given); exact task slot retained.",
		"window.complete(false, Model, nil)",
		"cancel(managed_input_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_committed=false, task_settled=false, termination_accepted=false, ui_session=1}",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	refused({ ["managed.bind_input"] = false, [PULL .. ".isRunning"] = World.RAISE }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(tag, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"error: Managed Ollama input refusal running-state probe raised: scripted failure [traceback].",
		"terminate 'Ollama model pull'",
		"window.complete(false, Model, nil)",
		"cancel(managed_input_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_committed=false, task_settled=false, termination_accepted=true, ui_session=1}",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
end

local function refuses_the_request_of_a_caller()
	local current = true
	with_binary(MANAGED, { ["managed.bind_input"] = function() current = false; return true end }, function(w)
		w.pull({ is_current = function() return current end })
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

local function stops_a_download_whose_input()
	refused({ [PULL .. ".closeInput"] = false }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(tag, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"closeInput 'Ollama model pull'",
		"error: The managed Ollama pull's request input could not be closed: false.",
		"terminate 'Ollama model pull'",
		"window.complete(false, Model, nil)",
		"cancel(managed_input_close_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_attempted=true, start_committed=true, task_settled=false, termination_accepted=true, ui_session=1}",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	refused({ [PULL .. ".closeInput"] = World.NIL }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(tag, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"closeInput 'Ollama model pull'",
		"error: The managed Ollama pull's request input could not be closed: nil.",
		"terminate 'Ollama model pull'",
		"window.complete(false, Model, nil)",
		"cancel(managed_input_close_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_attempted=true, start_committed=true, task_settled=false, termination_accepted=true, ui_session=1}",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	refused({ [PULL .. ".closeInput"] = World.RAISE }, {
		"receipt.handles(/managed/ollama)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(tag, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"closeInput 'Ollama model pull'",
		"error: The managed Ollama pull's request input could not be closed: scripted failure.",
		"terminate 'Ollama model pull'",
		"window.complete(false, Model, nil)",
		"cancel(managed_input_close_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_attempted=true, start_committed=true, task_settled=false, termination_accepted=true, ui_session=1}",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
end

helpers.describe("Ollama manager: refused managed download", function()
	helpers.it("needs the native interpreter", needs_the_native_interpreter)
	helpers.it("rolls back a preparation that is not ready", rolls_back_a_preparation_that_is_not_ready)
	helpers.it("keeps a preparation it cannot roll back until a pause can", keeps_a_preparation_it_cannot)
	helpers.it("keeps a preparation without a registry able to adopt it", keeps_a_preparation_without_a_registry)
	helpers.it("refuses a nested rollback of the same preparation", refuses_a_nested_rollback_of_the_same)
	helpers.it("rolls back a request the task did not take", rolls_back_a_request_the_task)
	helpers.it("keeps the slot when the refused request cannot be rolled back", keeps_the_slot_when_the_refused)
	helpers.it("refuses the request of a caller that left while it was bound", refuses_the_request_of_a_caller)
	helpers.it("stops a download whose input could not be closed", stops_a_download_whose_input)
end)
