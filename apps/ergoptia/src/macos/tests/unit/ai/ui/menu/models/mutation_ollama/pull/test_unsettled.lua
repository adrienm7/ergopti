--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_unsettled.lua

--- ==============================================================================
--- MODULE: Ollama Manager Unsettled Download Tests
--- DESCRIPTION:
--- Pins what stays owned when an ended download cannot be settled, and which
--- repeated end still settles it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local OWNER = "Ollama requirement pull"

local with_running = Runs.downloading





-- ==================================================
-- ==================================================
-- ======= 1/ Download that cannot be settled =======
-- ==================================================
-- ==================================================

--- Ends one download whose receipt is refused.
local function unsettled(options, expected)
	options.prepare = function(w)
		w.modes["receipt.retire"] = false
		w.retire_reason = "receipt_empty"
		w.owned = w.lifecycle()
	end
	with_running(options, function(w)
		if options.before then options.before(w) end
		w.skip()
		w.returned(w.pull_task.done(options.code or 78, options.stdout, options.stderr))
		w.slots()
		w.idle()
		w.expect(expected)
	end)
end

local function keeps_the_slot_and_logs()
	unsettled({ stdout = "one\ntwo\n " }, {
		"receipt.retire(<Ollama model pull>, 78)",
		"error: Managed model pull retirement is pending (receipt_empty); exact task slot retained.",
		"error: The Ollama pull of Model ended (code 78) but its task could not be settled; last output: two.",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	unsettled({}, {
		"receipt.retire(<Ollama model pull>, 78)",
		"error: Managed model pull retirement is pending (receipt_empty); exact task slot retained.",
		"error: The Ollama pull of Model ended (code 78) but its task could not be settled; last output: none.",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	unsettled({ stderr = "errors" }, {
		"receipt.retire(<Ollama model pull>, 78)",
		"error: Managed model pull retirement is pending (receipt_empty); exact task slot retained.",
		"error: The Ollama pull of Model ended (code 78) but its task could not be settled; last output: errors.",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
	local options = { stdout = " end" }
	options.before = function(w) w.pull_task.chunk(nil, "start", "") end
	unsettled(options, {
		"receipt.retire(<Ollama model pull>, 78)",
		"error: Managed model pull retirement is pending (receipt_empty); exact task slot retained.",
		"error: The Ollama pull of Model ended (code 78) but its task could not be settled; last output: start end.",
		"window.complete(false, Model, nil)",
		"cancel(process_failed)",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
end

local function shortens_the_helper_very_long()
	with_running({ modes = { ["receipt.retire"] = false } }, function(w)
		w.pull_task.done(78, string.rep("y", 301), "")
		helpers.assert_eq(w.log[3], "error: The Ollama pull of Model ended (code 78) but its task could not be settled;"
			.. " last output: " .. string.rep("y", 300) .. ".", "the shortened line")
	end)
end

local function names_a_cancelled_download_that_cannot()
	local options = {}
	options.before = function(w) w.window.options.on_cancel() end
	unsettled(options, {
		"receipt.retire(<Ollama model pull>, 78)",
		"error: Managed model pull retirement is pending (receipt_empty); exact task slot retained.",
		"error: The Ollama pull of Model ended (code 78) but its task could not be settled; last output: none.",
		"window.complete(false, Model, nil)",
		"cancel(user_cancelled)",
		"=> false",
		"slots: {ollama_pull=<Ollama model pull>}",
		"idle: false",
	})
end

local function settles_on_a_repeated_terminal()
	with_running({ modes = { ["receipt.retire"] = World.RAISE } }, function(w)
		w.pull_task.done(78, "", "")
		w.skip()
		w.modes["receipt.retire"] = nil
		w.returned(w.pull_task.done(0, "", ""))
		w.returned(w.pull_task.done(78, "", ""))
		w.returned(w.pull_task.done(78, "", ""))
		w.slots()
		w.idle()
		w.expect({
			"=> false",
			"receipt.retire(<Ollama model pull>, 78)",
			"=> true",
			"=> false",
			"slots: {}",
			"idle: true",
		})
	end)
end

local function ignores_a_terminal_delivered_while_the_receipt()
	with_running({}, function(w)
		w.modes["receipt.retire"] = function()
			w.returned(w.pull_task.done(1, "", ""))
			return true
		end
		w.pull_task.done(1, "", "")
		w.expect({
			"receipt.retire(<Ollama model pull>, 1)",
			"=> false",
			"admission.push()",
			"admission.finish(1)",
			"error: The Ollama pull of Model failed (code 1): no output.",
			"notify ollama.fail_title | ollama.download_error(Model) | error",
			"window.complete(false, Model, nil)",
			"cancel(process_failed)",
		})
	end)
end

local function releases_the_parent_only_after()
	with_running({ prepare = function(w) w.owned = w.lifecycle() end }, function(w)
		w.pull_task.done(15, "", "")
		w.pull({ _requirement_lifecycle = w.owned })
		w.skip()
		w.pull_task.done(1, "", "")
		w.state(OWNER)
		w.expect({
			"receipt.retire(<Ollama model pull>, 1)",
			"admission.push()",
			"admission.finish(1)",
			"error: The Ollama pull of Model failed (code 1): no output.",
			"notify ollama.fail_title | ollama.download_error(Model) | error",
			"window.complete(false, Model, nil)",
			"cancel(process_failed)",
			"settle pull owner: true",
			"state of 'Ollama requirement pull': {authorized=true, callback_status=1, cancel_requested=false, completion_dispatching=false, completion_seen=true, receipt_joining=false, requirement_registered=false, retry_acquiring=false, retry_acquisition_valid=false, retry_awaiting_delivery=false, retry_cancel_requested=false, retry_delivery_seen=false, retry_requested=false, retry_started=false, settled=true, start_attempted=true, start_committed=true, task_settled=true, termination_accepted=false, ui_session=2}",
		})
	end)
end

helpers.describe("Ollama manager: download that cannot be settled", function()
	helpers.it("keeps the slot and logs the helper's last words", keeps_the_slot_and_logs)
	helpers.it("shortens the helper's very long last words", shortens_the_helper_very_long)
	helpers.it("names a cancelled download that cannot be settled as cancelled", names_a_cancelled_download_that_cannot)
	helpers.it("settles on a repeated terminal with the same code only", settles_on_a_repeated_terminal)
	helpers.it("ignores a terminal delivered while the receipt is checked", ignores_a_terminal_delivered_while_the_receipt)
	helpers.it("releases the parent only after the verdict was delivered", releases_the_parent_only_after)
end)
