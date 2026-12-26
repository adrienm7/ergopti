--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_start_and_stop.lua

--- ==============================================================================
--- MODULE: Ollama Manager Download Start and Stop Tests
--- DESCRIPTION:
--- Pins the command of a download, the request of a managed one, and how a
--- running download is stopped.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local PULL = "Ollama model pull"
local OWNER = "Ollama requirement pull"
local FOREIGN = { path = "/opt/home brew/ollama", source = "homebrew" }
local MANAGED = { path = "/managed/ollama", source = "native_managed" }

local with_binary = Runs.over_binary





-- ===================================
-- ===================================
-- ======= 1/ Started download =======
-- ===================================
-- ===================================

local function asks_a_user_own_ollama()
	with_binary(FOREIGN, nil, function(w)
		w.returned(w.manager.pull_model("Model", "a tag'1", nil, nil, { _requirement_lifecycle = w.lifecycle() }))
		w.state(OWNER)
		w.slots()
		w.idle()
		w.expect({
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'a tag'\\''1'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'a tag'\\''1'} (five arguments)",
			"adopt 'Ollama requirement pull'",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"=> true",
			"state of 'Ollama requirement pull': {authorized=true, cancel_requested=false, completion_dispatching=false, completion_seen=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_attempted=true, start_committed=true, task_settled=false, termination_accepted=false, ui_session=1}",
			"slots: {ollama_pull=<Ollama model pull>}",
			"idle: false",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama progress prior session",
			"menu_llm.ollama / Ollama progress session",
			"menu_llm.ollama / Ollama progress session acquisition",
			"menu_llm.ollama / Ollama progress show",
			"menu_llm.ollama / Ollama progress visibility",
			"menu_llm.ollama / Ollama pull freshness check",
		})
	end)
end

local function resolves_the_company_route_for_an_ollama()
	with_binary({ path = "/x/ollama" }, nil, function(w)
		w.pull()
		w.expect({
			"opaque_prelude(OLLAMA-PULL, {pac_probe_client=ollama})",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, OPAQUE; exec '/x/ollama' pull 'tag'} (five arguments)",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"=> true",
		})
	end)
	with_binary(MANAGED, { ["receipt.handles"] = false }, function(w)
		w.pull()
		w.expect({
			"receipt.handles(/managed/ollama)",
			"opaque_prelude(OLLAMA-PULL, {pac_probe_client=ollama})",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, OPAQUE; exec '/managed/ollama' pull 'tag'} (five arguments)",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"=> true",
		})
	end)
end

local function hands_a_managed_download_its_private()
	with_binary(MANAGED, nil, function(w)
		w.pull({ _requirement_lifecycle = w.lifecycle() })
		w.state(OWNER)
		w.slots()
		w.idle()
		w.expect({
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
			"=> true",
			"state of 'Ollama requirement pull': {authorized=true, cancel_requested=false, completion_dispatching=false, completion_seen=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_attempted=true, start_committed=true, task_settled=false, termination_accepted=false, ui_session=1}",
			"slots: {ollama_pull=<Ollama model pull>}",
			"idle: false",
		})
	end)
end

local function creates_the_shared_slots_when_the_menu()
	with_binary(FOREIGN, nil, function(w)
		w.deps.active_tasks = nil
		w.pull()
		w.slots()
		w.expect({
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"=> true",
			"slots: {ollama_pull=<Ollama model pull>}",
		})
	end)
end

local function runs_without_a_lifecycle_that_cannot()
	with_binary(FOREIGN, nil, function(w)
		w.pull({ _requirement_lifecycle = {} })
		w.expect({
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"=> true",
		})
		w.returned(w.pull_task.done(1, "", ""))
		w.slots()
		w.idle()
		w.skip()
		w.pull({ _requirement_lifecycle = { adopt = "text" } })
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

helpers.describe("Ollama manager: started download", function()
	helpers.it("asks a user's own Ollama for the model behind the network prelude", asks_a_user_own_ollama)
	helpers.it("resolves the company route for an Ollama that is not the user's own", resolves_the_company_route_for_an_ollama)
	helpers.it("hands a managed download its private request, then closes its input", hands_a_managed_download_its_private)
	helpers.it("creates the shared slots when the menu has none", creates_the_shared_slots_when_the_menu)
	helpers.it("runs without a lifecycle that cannot adopt", runs_without_a_lifecycle_that_cannot)
end)





-- ===================================
-- ===================================
-- ======= 2/ Stopped download =======
-- ===================================
-- ===================================

--- Runs a scenario over one running download.
local function with_running(modes, callback, opts)
	with_binary(FOREIGN, modes, function(w)
		opts = opts or {}
		opts._requirement_lifecycle = w.lifecycle()
		w.pull(opts)
		w.skip()
		w.cancel = w.window.options and w.window.options.on_cancel
		callback(w)
	end)
end

local function stops_the_download_the_user()
	with_running(nil, function(w)
		w.returned(w.cancel())
		w.returned(w.cancel())
		w.state(OWNER)
		w.slots()
		w.expect({
			"terminate 'Ollama model pull'",
			"=> true",
			"=> true",
			"state of 'Ollama requirement pull': {authorized=false, cancel_requested=true, completion_dispatching=false, completion_seen=false, requirement_registered=true, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=false, start_attempted=true, start_committed=true, task_settled=false, termination_accepted=true, ui_session=1}",
			"slots: {ollama_pull=<Ollama model pull>}",
		})
		w.returned(w.pull_task.chunk(nil, "late output", ""))
		w.returned(w.pull_task.done(0, "", ""))
		w.state(OWNER)
		w.slots()
		w.idle()
		w.expect({
			"=> true",
			"receipt.retire(<Ollama model pull>, 0)",
			"notify ollama.cancelled_title | ollama.download_cancelled | warning",
			"window.complete(false, Model, nil)",
			"cancel(user_cancelled)",
			"settle pull owner: true",
			"=> false",
			"state of 'Ollama requirement pull': {authorized=false, callback_status=0, cancel_requested=true, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=true, ui_session=1}",
			"slots: {}",
			"idle: true",
		})
		w.returned(w.cancel())
		w.returned(w.pull_task.done(0, "", ""))
		w.expect({
			"=> true",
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
			"menu_llm.ollama / Ollama pull termination",
		})
	end)
end

local function reports_a_stop_the_task()
	with_running({ [PULL .. ".terminate"] = false }, function(w)
		w.returned(w.cancel())
		w.modes[PULL .. ".terminate"] = World.RAISE
		w.returned(w.cancel())
		w.modes[PULL .. ".terminate"] = nil
		w.returned(w.cancel())
		w.expect({
			"terminate 'Ollama model pull'",
			"error: Ollama pull cancellation was refused: false.",
			"cancel(termination_refused)",
			"window.complete(false, Model, nil)",
			"=> false",
			"terminate 'Ollama model pull'",
			"callback 'Ollama pull termination' raised: scripted failure [traceback].",
			"error: Ollama pull cancellation was refused: scripted failure [traceback].",
			"window.complete(false, Model, nil)",
			"=> false",
			"terminate 'Ollama model pull'",
			"=> true",
		})
	end)
	with_running({ [PULL .. ".terminate"] = World.ABSENT }, function(w)
		w.returned(w.cancel())
		w.expect({
			"error: Ollama pull cancellation refused: terminate() is unavailable.",
			"cancel(termination_refused)",
			"window.complete(false, Model, nil)",
			"=> false",
		})
	end)
end

local function accepts_a_download_that_ended()
	with_running({ [PULL .. ".terminate"] = function(task) task.done(15, "", ""); return false end }, function(w)
		w.returned(w.cancel())
		w.slots()
		w.idle()
		w.expect({
			"terminate 'Ollama model pull'",
			"receipt.retire(<Ollama model pull>, 15)",
			"notify ollama.cancelled_title | ollama.download_cancelled | warning",
			"window.complete(false, Model, nil)",
			"cancel(user_cancelled)",
			"settle pull owner: true",
			"=> true",
			"slots: {}",
			"idle: true",
		})
	end)
end

local function does_not_stop_a_download()
	with_running(nil, function(w)
		w.deps.active_tasks.ollama_pull = { world_name = "other" }
		w.returned(w.cancel())
		w.returned(w.pull_task.done(0, "", ""))
		w.expect({
			"=> false",
			"=> false",
		})
	end)
end

local function pauses_once_the_stopped_download()
	with_running(nil, function(w)
		local pause = w.pauses[OWNER]
		w.returned(pause())
		w.returned(pause())
		w.idle()
		w.expect({
			"terminate 'Ollama model pull'",
			"=> false",
			"=> false",
			"idle: false",
		})
		w.returned(w.pull_task.done(15, "", ""))
		w.returned(pause())
		w.idle()
		w.expect({
			"receipt.retire(<Ollama model pull>, 15)",
			"notify ollama.cancelled_title | ollama.download_cancelled | warning",
			"window.complete(false, Model, nil)",
			"cancel(user_cancelled)",
			"settle pull owner: true",
			"=> false",
			"=> true",
			"idle: true",
		})
	end)
end

local function discards_the_output_and_result()
	with_running({ [PULL .. ".terminate"] = false }, function(w)
		w.returned(w.pauses[OWNER]())
		w.returned(w.pull_task.chunk(nil, "late", ""))
		w.returned(w.pull_task.done(0, "", ""))
		w.expect({
			"terminate 'Ollama model pull'",
			"error: Ollama pull cancellation was refused: false.",
			"cancel(termination_refused)",
			"window.complete(false, Model, nil)",
			"=> false",
			"=> true",
			"receipt.retire(<Ollama model pull>, 0)",
			"notify ollama.cancelled_title | ollama.download_cancelled | warning",
			"window.complete(false, Model, nil)",
			"settle pull owner: true",
			"=> false",
		})
	end)
end

local function stops_a_download_whose_caller()
	local current = true
	with_binary(FOREIGN, { [PULL .. ".start"] = function() current = false; return true end }, function(w)
		w.pull({ is_current = function() return current end })
		w.slots()
		w.expect({
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"cancel(stale)",
			"terminate 'Ollama model pull'",
			"=> false",
			"slots: {ollama_pull=<Ollama model pull>}",
		})
		w.returned(w.pull_task.done(0, "", ""))
		w.slots()
		w.expect({
			"receipt.retire(<Ollama model pull>, 0)",
			"notify ollama.cancelled_title | ollama.download_cancelled | warning",
			"window.complete(false, Model, nil)",
			"=> false",
			"slots: {}",
		})
	end)
end

local function stops_a_download_whose_caller_left()
	local current = true
	with_binary(FOREIGN, { [PULL .. ".start"] = function(task)
		task.chunk(nil, "one", "")
		task.chunk(nil, "two", "")
		current = false
		return true
	end }, function(w)
		w.pull({ is_current = function() return current end })
		w.expect({
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"cancel(stale)",
			"terminate 'Ollama model pull'",
			"=> false",
		})
	end)
end

local function publishes_the_output_and_first()
	with_binary(FOREIGN, { [PULL .. ".start"] = function(task)
		helpers.assert_eq(task.chunk(nil, "one", ""), true, "an early chunk")
		task.chunk(nil, "", "two")
		helpers.assert_eq(task.done(3, "three", "four"), true, "an early result")
		task.chunk(nil, "after", "")
		task.done(0, "", "")
		return true
	end }, function(w)
		w.pull()
		w.slots()
		w.idle()
		w.expect({
			"prelude(OLLAMA-PULL)",
			"window.show({kind=ollama_model, model=Model, terminal_cmd=ollama pull 'tag'})",
			"window.update(0, nil, nil, ollama.downloading)",
			"task 'Ollama model pull': /bin/bash {-c, PRELUDE; exec '/opt/home brew/ollama' pull 'tag'} (five arguments)",
			"receipt.mark_start_attempted(<Ollama model pull>)",
			"start 'Ollama model pull' as 'Ollama model pull'",
			"admission.push()",
			"window.update(0, nil, nil, one)",
			"admission.push(two)",
			"window.update(0, nil, nil, two)",
			"receipt.retire(<Ollama model pull>, 3)",
			"admission.push(four)",
			"admission.finish(3)",
			"error: The Ollama pull of Model failed (code 3): onetwothreefour.",
			"notify ollama.fail_title | ollama.download_error(Model) | error",
			"window.complete(false, Model, nil)",
			"cancel(process_failed)",
			"=> false",
			"slots: {}",
			"idle: true",
		})
	end)
end

local function cleans_up_only_the_download()
	World.run(nil, function(w)
		w.returned(w.manager.cleanup_pending_pull(nil))
		w.returned(w.manager.cleanup_pending_pull({}))
		w.deps.active_tasks.ollama_pull = w.deps
		w.returned(w.manager.cleanup_pending_pull(w.deps))
		w.deps.active_tasks = "text"
		w.returned(w.manager.cleanup_pending_pull(w.deps))
		w.expect({
			"=> false",
			"=> false",
			"=> false",
			"=> false",
		})
	end)
end

helpers.describe("Ollama manager: stopped download", function()
	helpers.it("stops the download the user cancelled and says so once it ended", stops_the_download_the_user)
	helpers.it("reports a stop the task refused, and lets the user try again", reports_a_stop_the_task)
	helpers.it("accepts a download that ended inside its own stop", accepts_a_download_that_ended)
	helpers.it("does not stop a download that no longer holds the slot", does_not_stop_a_download)
	helpers.it("pauses once the stopped download has ended", pauses_once_the_stopped_download)
	helpers.it("discards the output and result of a paused download that would not stop", discards_the_output_and_result)
	helpers.it("stops a download whose caller left while it started", stops_a_download_whose_caller)
	helpers.it("stops a download whose caller left while its early output was read", stops_a_download_whose_caller_left)
	helpers.it("publishes the output and first result delivered inside an accepted start", publishes_the_output_and_first)
	helpers.it("cleans up only the download that holds the slot", cleans_up_only_the_download)
end)
