--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_finished.lua

--- ==============================================================================
--- MODULE: Ollama Manager Finished Download Tests
--- DESCRIPTION:
--- Pins the load check of a downloaded model and the reason logged when it does
--- not load.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local PULL = "Ollama model pull"

local with_running = Runs.downloading
local finished = Runs.finished





-- ====================================
-- ====================================
-- ======= 1/ Finished download =======
-- ====================================
-- ====================================

local function loads_the_downloaded_model_then()
	with_running({ opts = {} }, function(w)
		w.returned(w.pull_task.done(0, "", ""))
		w.slots()
		w.expect({
			"receipt.retire(<Ollama model pull>, 0)",
			"admission.push()",
			"admission.finish(0)",
			"window.complete(true, Model, nil)",
			"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=Model, options={num_predict=1, thinking_budget=0}, stream=false, think=think:Model}",
			"http.onSettled()",
			"=> true",
			"slots: {}",
		})
		w.returned(w.http.respond({ status = 200 }))
		w.idle()
		w.expect({
			"notify ollama.model_installed_title | ollama.model_ready(Model) | success",
			"success()",
			"=> ",
			"idle: true",
		})
		w.returned(w.pull_task.done(0, "", ""))
		w.returned(w.pull_task.chunk(nil, "late", ""))
		w.expect({
			"=> false",
			"=> true",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama model-load freshness check",
			"menu_llm.ollama / Ollama model-load success",
			"menu_llm.ollama / Ollama progress prior session",
			"menu_llm.ollama / Ollama progress session",
			"menu_llm.ollama / Ollama progress session acquisition",
			"menu_llm.ollama / Ollama progress show",
			"menu_llm.ollama / Ollama progress visibility",
			"menu_llm.ollama / Ollama pull freshness check",
			"menu_llm.ollama / Ollama pull success",
		})
	end)
end

--- Ends one download whose model then does not load.
local function unloadable(modes, target, expected)
	World.run({ binary = { path = "/opt/ollama", source = "homebrew" }, modes = modes }, function(w)
		w.manager.pull_model(target, "tag", w.callback("success"), w.callback("cancel"),
			{ _requirement_lifecycle = w.lifecycle() })
		w.skip()
		w.tasks[PULL].done(0, "", "")
		if w.http and w.http.respond and w.modes["http.post"] == nil then
			w.returned(w.http.respond({ status = 500, body = "broken" }))
		end
		w.expect(expected)
	end)
end

local function logs_why_a_downloaded_model()
	unloadable({}, "Model", {
		"receipt.retire(<Ollama model pull>, 0)",
		"admission.push()",
		"admission.finish(0)",
		"window.complete(true, Model, nil)",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=Model, options={num_predict=1, thinking_budget=0}, stream=false, think=think:Model}",
		"http.onSettled()",
		"settle pull owner: true",
		"load_failed(500, broken)",
		"error: The Ollama model Model was pulled but does not load: broken.",
		"cancel(model_load_failed)",
		"=> ",
	})
	unloadable({ json = World.RAISE }, "Model", {
		"receipt.retire(<Ollama model pull>, 0)",
		"admission.push()",
		"admission.finish(0)",
		"window.complete(true, Model, nil)",
		"error: The Ollama model Model was pulled but does not load: encode_error.",
		"cancel(model_load_failed)",
		"settle pull owner: true",
	})
	unloadable({ ["http.post"] = false }, "Model", {
		"receipt.retire(<Ollama model pull>, 0)",
		"admission.push()",
		"admission.finish(0)",
		"window.complete(true, Model, nil)",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=Model, options={num_predict=1, thinking_budget=0}, stream=false, think=think:Model}",
		"http.onSettled()",
		"http.cancel()",
		"settle pull owner: false",
		"error: The Ollama model Model was pulled but does not load: http_dispatch_refused.",
		"cancel(model_load_failed)",
		"settle pull owner: true",
	})
	unloadable({}, "", {
		"receipt.retire(<Ollama model pull>, 0)",
		"admission.push()",
		"admission.finish(0)",
		"window.complete(true, , nil)",
		"error: The Ollama model  was pulled but does not load: invalid_model.",
		"cancel(model_load_failed)",
		"settle pull owner: true",
	})
	unloadable({}, 12, {
		"receipt.retire(<Ollama model pull>, 0)",
		"admission.push()",
		"admission.finish(0)",
		"window.complete(true, 12, nil)",
		"error: The Ollama model 12 was pulled but does not load: invalid_model.",
		"cancel(model_load_failed)",
		"settle pull owner: true",
	})
end

local function logs_a_load_request_the_registry()
	local adoptions = 0
	with_running({ prepare = function(w)
		w.owner_lifecycle = w.lifecycle(function() adoptions = adoptions + 1; return adoptions == 1 end)
	end, opts = nil }, function(w)
		w.pull_task.done(0, "", "")
		w.skip()
		w.pull({ _requirement_lifecycle = w.owner_lifecycle })
		w.skip()
		w.pull_task.done(0, "", "")
		w.expect({
			"receipt.retire(<Ollama model pull>, 0)",
			"admission.push()",
			"admission.finish(0)",
			"window.complete(true, Model, nil)",
			"adopt 'Ollama requirement loadability HTTP'",
			"error: The Ollama model Model was pulled but does not load: requirement_owner_adoption_refused.",
			"cancel(model_load_failed)",
			"settle pull owner: true",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama model-load failure",
			"menu_llm.ollama / Ollama model-load freshness check",
			"menu_llm.ollama / Ollama progress prior session",
			"menu_llm.ollama / Ollama progress session",
			"menu_llm.ollama / Ollama progress session acquisition",
			"menu_llm.ollama / Ollama progress show",
			"menu_llm.ollama / Ollama progress visibility",
			"menu_llm.ollama / Ollama pull cancellation",
			"menu_llm.ollama / Ollama pull freshness check",
		})
	end)
end

local function settles_the_owned_load_request()
	with_running({ prepare = function(w) w.owned = w.lifecycle() end }, function(w)
		w.pull_task.done(15, "", "")
		w.pull({ _requirement_lifecycle = w.owned })
		w.pull_task.done(0, "", "")
		w.skip()
		w.returned(w.pauses["Ollama requirement loadability HTTP"]())
		w.returned(w.http.settled())
		w.expect({
			"http.cancel()",
			"settle pull owner: false",
			"=> true",
			"=> false",
		})
	end)
end

local function names_a_stale_load_as()
	local current = true
	with_running({ opts = { is_current = function() return current end } }, function(w)
		w.pull_task.done(0, "", "")
		w.skip()
		current = false
		w.returned(w.http.respond({ status = 200 }))
		w.expect({
			"cancel(stale)",
			"=> ",
		})
	end)
	with_running({}, function(w)
		w.pull_task.done(0, "", "")
		w.skip()
		w.modes.origin = "http://127.0.0.1:1"
		w.returned(w.http.respond({ status = 200 }))
		w.expect({
			"cancel(stale)",
			"=> ",
		})
	end)
end

local function sends_no_load_request_for_a_caller()
	local left
	local opts = { is_current = function()
		if left == nil then return true end
		left = left - 1
		return left >= 0
	end }
	with_running({ opts = opts }, function(w)
		left = 2
		w.pull_task.done(0, "", "")
		w.expect({
			"receipt.retire(<Ollama model pull>, 0)",
			"admission.push()",
			"admission.finish(0)",
			"window.complete(true, Model, nil)",
			"cancel(stale)",
		})
	end)
	left = nil
	with_running({ opts = opts }, function(w)
		left = 3
		w.pull_task.done(0, "", "")
		w.expect({
			"receipt.retire(<Ollama model pull>, 0)",
			"admission.push()",
			"admission.finish(0)",
			"window.complete(true, Model, nil)",
			"cancel(stale)",
		})
	end)
end

local function does_not_announce_a_success()
	with_running({}, function(w)
		w.pull_task.done(0, "", "")
		w.skip()
		w.http.respond({ status = 200 })
		w.http.respond({ status = 500 })
		w.expect({
			"notify ollama.model_installed_title | ollama.model_ready(Model) | success",
			"success()",
			"load_failed(500, )",
		})
	end)
end

local function ends_without_a_verdict_when_the_caller()
	local current = true
	local options = { code = 0, window_open = true, opts = { is_current = function() return current end } }
	options.before = function() current = false end
	finished(options, {
		"receipt.retire(<Ollama model pull>, 0)",
		"cancel(stale)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

local function ends_without_a_verdict_when_the_caller_left()
	local current = true
	local options = { code = 0, window_open = true, opts = { is_current = function() return current end } }
	options.prepare = function(w)
		w.network_receipt = { exit = 0 }
		w.modes.report = function() current = false; return { kind = "offline", message_key = "network.offline" } end
	end
	finished(options, {
		"receipt.retire(<Ollama model pull>, 0)",
		"admission.push()",
		"admission.finish(0)",
		"admission.report({exit=0}, {})",
		"cancel(stale)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

local function names_a_direct_connection_that_worked()
	finished({ code = 0, stderr = "PAC-FALLBACK:script" }, {
		"receipt.retire(<Ollama model pull>, 0)",
		"admission.push(PAC-FALLBACK:script)",
		"admission.finish(0)",
		"info: The direct connection worked after the automatic network configuration failed (script).",
		"window.complete(true, Model, nil)",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=Model, options={num_predict=1, thinking_budget=0}, stream=false, think=think:Model}",
		"http.onSettled()",
		"=> true",
		"slots: {}",
		"idle: true",
	})
	local options = { code = 0 }
	options.before = function(w) w.pull_task.chunk(nil, "", "PAC-FALLBACK:script") end
	finished(options, {
		"receipt.retire(<Ollama model pull>, 0)",
		"admission.push()",
		"admission.finish(0)",
		"info: The direct connection worked after the automatic network configuration failed (script).",
		"window.complete(true, Model, nil)",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=Model, options={num_predict=1, thinking_budget=0}, stream=false, think=think:Model}",
		"http.onSettled()",
		"=> true",
		"slots: {}",
		"idle: true",
	})
end

local function treats_a_terminated_download_as()
	finished({ code = 15 }, {
		"receipt.retire(<Ollama model pull>, 15)",
		"admission.push()",
		"admission.finish(15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"window.complete(false, Model, nil)",
		"cancel(terminated)",
		"=> false",
		"slots: {}",
		"idle: true",
	})
end

helpers.describe("Ollama manager: finished download", function()
	helpers.it("loads the downloaded model, then announces it", loads_the_downloaded_model_then)
	helpers.it("logs why a downloaded model does not load", logs_why_a_downloaded_model)
	helpers.it("logs a load request the registry refused to own", logs_a_load_request_the_registry)
	helpers.it("settles the owned load request once, whoever reports its end", settles_the_owned_load_request)
	helpers.it("names a stale load as stale, without an error", names_a_stale_load_as)
	helpers.it("sends no load request for a caller that left meanwhile", sends_no_load_request_for_a_caller)
	helpers.it("does not announce a success its caller refused to hear twice", does_not_announce_a_success)
	helpers.it("ends without a verdict when the caller left before the end", ends_without_a_verdict_when_the_caller)
	helpers.it("ends without a verdict when the caller left while the network was reported", ends_without_a_verdict_when_the_caller_left)
	helpers.it("names a direct connection that worked after the automatic one failed", names_a_direct_connection_that_worked)
	helpers.it("treats a terminated download as cancelled", treats_a_terminated_download_as)
end)
