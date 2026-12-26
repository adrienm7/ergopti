--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_refusals.lua

--- ==============================================================================
--- MODULE: Ollama Manager Refused Download Tests
--- DESCRIPTION:
--- Pins who may refuse a download, and what each refusal leaves in the shared
--- slot.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local PULL = "Ollama model pull"
local OWNER = "Ollama requirement pull"
local FOREIGN = { path = "/opt/home brew/ollama", source = "homebrew" }

local with_binary = Runs.over_binary





-- ===================================
-- ===================================
-- ======= 1/ Refused download =======
-- ===================================
-- ===================================

local function refuses_a_stale_caller_a_busy()
	with_binary({ err = "gone" }, nil, function(w)
		w.pull({ is_current = function() return false end })
		w.pull({ is_current = function() return 1 end })
		w.pull({ is_current = function() error("scripted failure") end })
		w.pull()
		w.deps.active_tasks.ollama_pull = { world_name = "other" }
		w.pull()
		w.slots()
		w.idle()
		w.expect({
			"cancel(stale)",
			"=> false",
			"cancel(stale)",
			"=> false",
			"callback 'Ollama pull freshness check' raised: scripted failure [traceback].",
			"cancel(stale)",
			"=> false",
			"error: Cannot pull a model because Ollama executable resolution failed: gone",
			"notify ollama.fail_title | ollama.download_error(Model) | error",
			"cancel(binary_unavailable)",
			"=> false",
			"warn: Ollama pull for Model refused while another pull owns the slot.",
			"cancel(busy)",
			"=> false",
			"slots: {ollama_pull=<other>}",
			"idle: true",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama pull cancellation",
			"menu_llm.ollama / Ollama pull freshness check",
		})
	end)
end

local function refuses_the_download_when_the_network()
	with_binary(FOREIGN, { prelude = "no policy" }, function(w)
		w.pull()
		w.idle()
		w.expect({
			"prelude(OLLAMA-PULL)",
			"error: The Ollama model pull cannot start: no policy.",
			"cancel(network_policy_missing)",
			"=> false",
			"idle: true",
		})
	end)
	with_binary({ path = "/x/ollama" }, { prelude = "no policy" }, function(w)
		w.pull()
		w.expect({
			"opaque_prelude(OLLAMA-PULL, {pac_probe_client=ollama})",
			"error: The Ollama model pull cannot start: no policy.",
			"cancel(network_policy_missing)",
			"=> false",
		})
	end)
end

local function names_a_refused_proxy_sign()
	with_binary({ path = "/x/ollama" }, nil, function(w)
		w.relay_refusal = "wrong_password"
		w.pull()
		w.idle()
		w.expect({
			"error: The Ollama model pull is refused: the proxy sign-in relay refused (wrong_password).",
			"notify ollama.fail_title | network.relay.key | error",
			"cancel(proxy_relay_refused)",
			"=> false",
			"idle: true",
		})
	end)
	with_binary(FOREIGN, nil, function(w)
		w.relay_refusal = "wrong_password"
		w.pull()
		w.expect({
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"=> true",
		})
	end)
end

local function stops_at_once_when_the_caller()
	local current = true
	with_binary(FOREIGN, nil, function(w)
		w.modes["window.show"] = function() current = false; return true end
		w.pull({ is_current = function() return current end })
		w.slots()
		w.expect({
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"cancel(stale)",
			"=> false",
			"slots: {}",
		})
	end)
end

local function owns_no_task_when_the_caller()
	local current = true
	with_binary(FOREIGN, nil, function(w)
		w.modes[PULL .. ".create"] = function() current = false; return true end
		w.pull({ is_current = function() return current end })
		w.slots()
		w.idle()
		w.expect({
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
			"cancel(stale)",
			"=> false",
			"slots: {}",
			"idle: true",
		})
	end)
end

local function reports_a_task_that_could()
	with_binary(FOREIGN, { [PULL .. ".create"] = World.NIL }, function(w)
		w.pull()
		w.slots()
		w.idle()
		w.expect({
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
			"window.complete(false, Model, nil)",
			"cancel(task_construction_failed)",
			"=> false",
			"slots: {}",
			"idle: true",
		})
	end)
end

--- Starts one download over a refusal and records what is left of it.
local function refused(binary, modes, adoption, expected)
	with_binary(binary, modes, function(w)
		w.pull({ _requirement_lifecycle = w.lifecycle(adoption) })
		if w.children[OWNER] then w.state(OWNER) end
		w.slots()
		w.idle()
		w.expect(expected)
	end)
end

local function releases_a_download_the_registry()
	refused(FOREIGN, {}, false, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"receipt.rollback(<Ollama model pull>, nil)",
		"cancel(requirement_owner_adoption_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_committed=false, task_settled=true, termination_accepted=false, ui_session=1}",
		"slots: {}",
		"idle: true",
	})
end

local function stops_an_unadopted_download_whose()
	refused(FOREIGN, { [PULL .. ".isRunning"] = World.RAISE }, World.NIL, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"error: Ollama pull adoption refusal running-state probe raised: scripted failure [traceback].",
		"terminate 'Ollama model pull'",
		"cancel(requirement_owner_adoption_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_committed=false, task_settled=false, termination_accepted=true, ui_session=1}",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	refused(FOREIGN, { [PULL .. ".isRunning"] = true, [PULL .. ".terminate"] = false }, false, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"terminate 'Ollama model pull'",
		"error: Ollama pull cancellation was refused: false.",
		"cancel(termination_refused)",
		"window.complete(false, Model, nil)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_committed=false, task_settled=false, termination_accepted=false, ui_session=1}",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
end

local function releases_a_download_whose_start()
	refused(FOREIGN, { [PULL .. ".start"] = false }, nil, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"receipt.retire(<Ollama model pull>, nil)",
		"settle pull owner: true",
		"window.complete(false, Model, nil)",
		"cancel(task_start_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_attempted=true, start_committed=false, task_settled=true, termination_accepted=false, ui_session=1}",
		"slots: {}",
		"idle: true",
	})
	refused(FOREIGN, { ["receipt.mark"] = false }, nil, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"receipt.retire(<Ollama model pull>, nil)",
		"settle pull owner: true",
		"window.complete(false, Model, nil)",
		"cancel(task_start_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_attempted=true, start_committed=false, task_settled=true, termination_accepted=false, ui_session=1}",
		"slots: {}",
		"idle: true",
	})
	refused(FOREIGN, { ["receipt.mark"] = World.RAISE }, nil, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"receipt.retire(<Ollama model pull>, nil)",
		"settle pull owner: true",
		"window.complete(false, Model, nil)",
		"cancel(task_start_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_attempted=true, start_committed=false, task_settled=true, termination_accepted=false, ui_session=1}",
		"slots: {}",
		"idle: true",
	})
end

local function stops_a_download_whose_refused()
	refused(FOREIGN, { [PULL .. ".start"] = World.NIL, [PULL .. ".isRunning"] = World.RAISE }, nil, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"error: Ollama pull start refusal running-state probe raised: scripted failure [traceback].",
		"terminate 'Ollama model pull'",
		"window.complete(false, Model, nil)",
		"cancel(task_start_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_attempted=true, start_committed=false, task_settled=false, termination_accepted=true, ui_session=1}",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	local modes = {
		[PULL .. ".start"] = false, [PULL .. ".isRunning"] = true, [PULL .. ".terminate"] = World.ABSENT,
	}
	refused(FOREIGN, modes, nil, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"error: Ollama pull cancellation refused: terminate() is unavailable.",
		"cancel(termination_refused)",
		"window.complete(false, Model, nil)",
		"window.complete(false, Model, nil)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_attempted=true, start_committed=false, task_settled=false, termination_accepted=false, ui_session=1}",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
end

local function drops_the_result_and_output()
	local modes = { [PULL .. ".start"] = function(task)
		task.chunk(nil, "early", "")
		task.done(4, "early", "")
		task.done(5, "late", "")
		return false
	end }
	refused(FOREIGN, modes, nil, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"receipt.retire(<Ollama model pull>, 4)",
		"settle pull owner: true",
		"window.complete(false, Model, nil)",
		"cancel(task_start_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, callback_status=4, cancel_requested=true, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_attempted=true, start_committed=false, task_settled=true, termination_accepted=false, ui_session=1}",
		"slots: {}",
		"idle: true",
	})
end

local function keeps_the_slot_of_a_refused()
	refused(FOREIGN, { [PULL .. ".start"] = false, ["receipt.retire"] = false }, nil, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"receipt.retire(<Ollama model pull>, nil)",
		"error: Managed model pull retirement is pending (no reason given); exact task slot retained.",
		"window.complete(false, Model, nil)",
		"cancel(task_start_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_attempted=true, start_committed=false, task_settled=false, termination_accepted=false, ui_session=1}",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	refused(FOREIGN, { [PULL .. ".start"] = false, ["receipt.retire"] = World.RAISE }, nil, {
		"prelude(OLLAMA-PULL)",
		"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"receipt.retire(<Ollama model pull>, nil)",
		"error: Managed model pull retirement is pending (the receipt check raised); exact task slot retained.",
		"window.complete(false, Model, nil)",
		"cancel(task_start_refused)",
		"=> false",
		"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, receipt_joining=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_attempted=true, start_committed=false, task_settled=false, termination_accepted=false, ui_session=1}",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
end

helpers.describe("Ollama manager: refused download", function()
	helpers.it("refuses a stale caller, a busy slot and a missing Ollama", refuses_a_stale_caller_a_busy)
	helpers.it("refuses the download when the network prelude is missing", refuses_the_download_when_the_network)
	helpers.it("names a refused proxy sign-in, but not to a user's own Ollama", names_a_refused_proxy_sign)
	helpers.it("stops at once when the caller left while the window opened", stops_at_once_when_the_caller)
	helpers.it("owns no task when the caller left while the task was built", owns_no_task_when_the_caller)
	helpers.it("reports a task that could not be built", reports_a_task_that_could)
	helpers.it("releases a download the registry will not adopt", releases_a_download_the_registry)
	helpers.it("stops an unadopted download whose state is unknown", stops_an_unadopted_download_whose)
	helpers.it("releases a download whose start was refused before it ran", releases_a_download_whose_start)
	helpers.it("stops a download whose refused start left an unknown state", stops_a_download_whose_refused)
	helpers.it("drops the result and output a refused start had already delivered", drops_the_result_and_output)
	helpers.it("keeps the slot of a refused download whose receipt is not retired", keeps_the_slot_of_a_refused)
end)
