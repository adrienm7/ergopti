--- tests/unit/ai/ui/menu/models/mutation_ollama/requirements/test_model_load.lua

--- ==============================================================================
--- MODULE: Ollama Manager Requirement Model Load Tests
--- DESCRIPTION:
--- Pins the one-token load of an installed model, its repair and its refusals.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local PULL = "Ollama model pull"
local HTTP = "Ollama requirement loadability HTTP"

local with_list = Runs.listed





-- =========================================
-- =========================================
-- ======= 1/ Requirement model load =======
-- =========================================
-- =========================================

local function accepts_the_check_once_the_model()
	with_list({}, function(w)
		w.skip()
		w.returned(w.http.respond({ status = 200 }))
		w.idle()
		w.expect({
			"finish 'Ollama requirement success' with a callback",
			"success()",
			"=> ",
			"idle: false",
		})
		w.returned(w.http.settled())
		w.returned(w.http.settled())
		w.idle()
		w.returned(w.http.respond({ status = 200 }))
		w.expect({
			"settle child -> true",
			"=> true",
			"=> false",
			"idle: true",
			"=> ",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama caller requirement freshness check",
			"menu_llm.ollama / Ollama daemon ready",
			"menu_llm.ollama / Ollama model-load freshness check",
			"menu_llm.ollama / Ollama model-load success",
			"menu_llm.ollama / Ollama readiness probe completion",
			"menu_llm.ollama / Ollama readiness probe construction",
			"menu_llm.ollama / Ollama readiness probe start",
			"menu_llm.ollama / Ollama readiness waiter freshness check",
			"menu_llm.ollama / Ollama requirement freshness check",
		})
	end)
end

--- Answers the load request with one failure.
local function failed(result, load_failed, options, expected)
	with_list(options, function(w)
		w.skip()
		w.load_failed = load_failed
		w.returned(w.http.respond(result))
		w.http.settled()
		w.idle()
		w.expect(expected)
	end)
end

local function cancels_the_check_when_the_model()
	failed({ status = 500, body = "busy" }, false, {}, {
		"load_failed(500, busy)",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(model_load_failed)",
		"=> ",
		"settle child -> true",
		"idle: true",
	})
	failed({ status = 404, body = 12 }, false, {}, {
		"load_failed(404, )",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(model_load_failed)",
		"=> ",
		"settle child -> true",
		"idle: true",
	})
	failed("no table", false, {}, {
		"load_failed(nil, )",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(model_load_failed)",
		"=> ",
		"settle child -> true",
		"idle: true",
	})
end

local function downloads_a_model_that_cannot()
	failed({ status = 500, body = "corrupt" }, true, {}, {
		"load_failed(500, corrupt)",
		"notify ollama.model_repair_title | ollama.model_repair(gemma) | info",
		"receipt.handles(/opt/ollama)",
		"window.show({kind=ollama_model, model=gemma, terminal_cmd=ollama pull 'gemma4:e2b'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(gemma4:e2b, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"closeInput 'Ollama model pull'",
		"=> ",
		"settle child -> true",
		"idle: false",
	})
	failed({ status = 500, body = "corrupt" }, true, { opts = { silent_notifications = true } }, {
		"load_failed(500, corrupt)",
		"receipt.handles(/opt/ollama)",
		"window.show({kind=ollama_model, model=gemma, terminal_cmd=ollama pull 'gemma4:e2b'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(gemma4:e2b, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"closeInput 'Ollama model pull'",
		"=> ",
		"settle child -> true",
		"idle: false",
	})
	failed({ status = 500, body = "corrupt" }, true, { opts = { silent_notifications = "yes" } }, {
		"load_failed(500, corrupt)",
		"notify ollama.model_repair_title | ollama.model_repair(gemma) | info",
		"receipt.handles(/opt/ollama)",
		"window.show({kind=ollama_model, model=gemma, terminal_cmd=ollama pull 'gemma4:e2b'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(gemma4:e2b, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"managed.bind_input(<Ollama model pull>)",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"closeInput 'Ollama model pull'",
		"=> ",
		"settle child -> true",
		"idle: false",
	})
end

local function cancels_the_check_when_ollama()
	with_list({}, function(w)
		w.skip()
		w.load_failed, w.binary = true, {}
		w.http.respond({ status = 500, body = "corrupt" })
		w.expect({
			"load_failed(500, corrupt)",
			"finish 'Ollama requirement cancellation' with a callback",
			"cancel(model_load_failed)",
		})
	end)
end

local function reports_a_repair_download_that_was()
	failed({ status = 500, body = "corrupt" }, true, { modes = { [PULL .. ".create"] = World.NIL } }, {
		"load_failed(500, corrupt)",
		"notify ollama.model_repair_title | ollama.model_repair(gemma) | info",
		"receipt.handles(/opt/ollama)",
		"window.show({kind=ollama_model, model=gemma, terminal_cmd=ollama pull 'gemma4:e2b'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"receipt.prepare_owned(gemma4:e2b, 11435, /native/python3)",
		"task 'Ollama model pull': /native/managed {-IB, managed} (five arguments)",
		"adopt 'Ollama managed pull preparation'",
		"managed.rollback()",
		"settle child -> true",
		"window.complete(false, gemma, nil)",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(task_construction_failed)",
		"finish 'Ollama requirement cancellation' with a callback",
		"=> ",
		"settle child -> true",
		"idle: true",
	})
end

local function answers_stale_when_the_caller()
	local current = true
	with_list({ opts = { is_current = function() return current end } }, function(w)
		w.skip()
		current = false
		w.returned(w.http.respond({ status = 200 }))
		w.expect({
			"finish 'Ollama requirement cancellation' with a callback",
			"cancel(stale)",
			"=> ",
		})
	end)
end

local function cancels_the_check_when_the_ollama()
	with_list({}, function(w)
		w.skip()
		w.modes.origin = "http://127.0.0.1:9999"
		w.returned(w.http.respond({ status = 200 }))
		w.expect({
			"finish 'Ollama requirement cancellation' with a callback",
			"cancel(model_load_failed)",
			"=> ",
		})
	end)
end

--- Runs a load whose request cannot be made.
local function unsent(modes, expected)
	with_list({ modes = modes }, function(w)
		w.idle()
		w.expect(expected)
	end)
end

local function reports_a_request_that_could()
	unsent({ json = World.RAISE }, {
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(model_load_failed)",
		"=> ",
		"idle: true",
	})
	unsent({ json = 12 }, {
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(model_load_failed)",
		"=> ",
		"idle: true",
	})
	unsent({ ["adopt." .. HTTP] = false }, {
		"settle child -> true",
		"adopt 'Ollama requirement loadability HTTP'",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(model_load_failed)",
		"=> ",
		"idle: true",
	})
	unsent({ ["http.post"] = false }, {
		"settle child -> true",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=gemma4:e2b, options={num_predict=1, thinking_budget=0}, stream=false, think=think:gemma4:e2b}",
		"http.onSettled()",
		"http.cancel()",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(model_load_failed)",
		"=> ",
		"idle: true",
	})
	unsent({ ["http.post"] = false, ["http.cancel"] = false }, {
		"settle child -> true",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=gemma4:e2b, options={num_predict=1, thinking_budget=0}, stream=false, think=think:gemma4:e2b}",
		"http.onSettled()",
		"http.cancel()",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(model_load_failed)",
		"=> ",
		"idle: false",
	})
	unsent({ ["http.post"] = World.NIL, ["http.cancel"] = World.RAISE, ["http.onSettled"] = World.ABSENT }, {
		"settle child -> true",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=gemma4:e2b, options={num_predict=1, thinking_budget=0}, stream=false, think=think:gemma4:e2b}",
		"http.cancel()",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(model_load_failed)",
		"=> ",
		"idle: false",
	})
end

local function answers_once_when_a_refused()
	unsent({ ["http.post"] = function(client) client.respond({ status = 500, body = "" }); return false end }, {
		"settle child -> true",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=gemma4:e2b, options={num_predict=1, thinking_budget=0}, stream=false, think=think:gemma4:e2b}",
		"load_failed(500, )",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(model_load_failed)",
		"http.onSettled()",
		"http.cancel()",
		"settle child -> true",
		"=> ",
		"idle: true",
	})
end

--- Pauses a load through the owner it registered.
local function paused(modes, expected)
	with_list({ modes = modes, opts = {} }, function(w)
		w.skip()
		local lifecycle_pause = w.pauses[HTTP]
		w.returned(lifecycle_pause())
		w.returned(lifecycle_pause())
		w.idle()
		w.expect(expected)
	end)
end

local function joins_the_pause_of_the_request()
	paused(nil, {
		"http.cancel()",
		"settle child -> true",
		"=> true",
		"http.cancel()",
		"=> true",
		"idle: false",
	})
	paused({ ["http.cancel"] = false }, {
		"http.cancel()",
		"=> false",
		"http.cancel()",
		"=> false",
		"idle: false",
	})
	paused({ ["http.cancel"] = World.RAISE }, {
		"http.cancel()",
		"=> false",
		"http.cancel()",
		"=> false",
		"idle: false",
	})
end

helpers.describe("Ollama manager: requirement model load", function()
	helpers.it("accepts the check once the model answered one token", accepts_the_check_once_the_model)
	helpers.it("cancels the check when the model fails for a reason a repair cannot fix", cancels_the_check_when_the_model)
	helpers.it("downloads a model that cannot be loaded once more, telling the user", downloads_a_model_that_cannot)
	helpers.it("cancels the check when Ollama vanished before the repair", cancels_the_check_when_ollama)
	helpers.it("reports a repair download that was refused", reports_a_repair_download_that_was)
	helpers.it("answers stale when the caller left while the model loaded", answers_stale_when_the_caller)
	helpers.it("cancels the check when the Ollama address changed while the model loaded", cancels_the_check_when_the_ollama)
	helpers.it("reports a request that could not be encoded, owned or sent", reports_a_request_that_could)
	helpers.it("answers once when a refused request had already failed", answers_once_when_a_refused)
	helpers.it("joins the pause of the request only when its cancellation settled", joins_the_pause_of_the_request)
end)
