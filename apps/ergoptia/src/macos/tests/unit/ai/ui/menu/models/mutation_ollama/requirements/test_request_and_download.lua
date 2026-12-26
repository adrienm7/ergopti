--- tests/unit/ai/ui/menu/models/mutation_ollama/requirements/test_request_and_download.lua

--- ==============================================================================
--- MODULE: Ollama Manager Requirement Request and Download Tests
--- DESCRIPTION:
--- Pins who may ask for a model, and how a missing model is downloaded once the
--- system check approved.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local LIST = "Ollama model requirement check"
local PULL = "Ollama model pull"

local with_ready = Runs.answered
local with_list = Runs.listed





-- ======================================
-- ======================================
-- ======= 1/ Requirement request =======
-- ======================================
-- ======================================

local function accepts_at_once_when_no_model()
	World.run(nil, function(w)
		w.returned(w.manager.check_requirements("", w.callback("success"), w.callback("cancel")))
		w.returned(w.manager.check_requirements(nil, w.callback("success", false), w.callback("cancel")))
		w.returned(w.manager.check_requirements("", nil, w.callback("cancel")))
		w.idle()
		w.expect({
			"finish 'Ollama requirement success' with a callback",
			"success()",
			"=> true",
			"finish 'Ollama requirement success' with a callback",
			"success()",
			"=> false",
			"finish 'Ollama requirement success'",
			"=> true",
			"idle: true",
		})
	end)
end

local function refuses_an_owner_the_registry()
	World.run({ deps = { script_control = {} } }, function(w)
		w.returned(w.manager.check_requirements("a:1", w.callback("success"), w.callback("cancel")))
		w.returned(w.manager.check_requirements("a:1", nil, nil, {}))
		w.returned(w.manager.check_requirements("a:1", nil, w.callback("cancel"), { requirement_owner = {} }))
		w.expect({
			"cancel(missing_requirement_owner)",
			"=> false",
			"=> false",
			"cancel(invalid_requirement_owner)",
			"=> false",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama requirement ownership refusal",
		})
	end)
end

local function leaves_the_caller_options_alone()
	local opts = { silent_notifications = true, custom = 7 }
	with_list({ opts = opts, list = "", prepare = function(w)
		w.deps.shared_system_check = function(model, backend, repo, proceed, cancel, passed)
			w.note("system check %s %s %s custom=%s", model, backend, repo, tostring(passed.custom))
			w.passed, w.proceed, w.declined = passed, proceed, cancel
			return true
		end
	end }, function(w)
		w.expect({
			"settle child -> true",
			"system check gemma Ollama gemma4:e2b custom=7",
			"=> ",
		})
		helpers.assert_eq(w.passed ~= opts, true, "the caller's table stays its own")
		helpers.assert_eq(opts.is_current, nil, "the caller's freshness check is not replaced")
		w.returned(w.declined("download_declined"))
		w.returned(w.proceed())
		w.idle()
		w.expect({
			"finish 'Ollama requirement cancellation' with a callback",
			"cancel(download_declined)",
			"=> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"=> false",
			"idle: true",
		})
	end)
end

local function answers_false_when_readiness_refused()
	World.run({ modes = { ["spawn.start"] = false, ["spawn.isSettled"] = true } }, function(w)
		w.returned(w.manager.check_requirements("a:1", w.callback("success"), nil))
		w.expect({
			"debug: Checking Ollama requirements for a:1…",
			"adopt 'Ollama requirement readiness'",
			"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
			"probe.start()",
			"settle child -> true",
			"finish 'Ollama requirement cancellation'",
			"finish 'Ollama requirement cancellation'",
			"=> false",
		})
	end)
end

helpers.describe("Ollama manager: requirement request", function()
	helpers.it("accepts at once when no model is asked for", accepts_at_once_when_no_model)
	helpers.it("refuses an owner the registry does not know", refuses_an_owner_the_registry)
	helpers.it("leaves the caller's options alone and hands them to the shared system check", leaves_the_caller_options_alone)
	helpers.it("answers false when readiness refused the request", answers_false_when_readiness_refused)
end)





-- =============================================
-- =============================================
-- ======= 2/ Requirement model download =======
-- =============================================
-- =============================================

--- Decides the download of one missing model.
local function missing(options, expected)
	options.list = ""
	with_list(options, function(w)
		w.idle()
		w.expect(expected)
	end)
end

local function offers_the_runtime_when_ollama()
	with_ready({}, function(w)
		w.skip()
		w.binary = {}
		w.returned(w.tasks[LIST].done(0, ""))
		w.idle()
		w.expect({
			"settle child -> true",
			"offer the ollama runtime",
			"finish 'Ollama requirement cancellation' with a callback",
			"cancel(download_dispatch_refused)",
			"=> ",
			"idle: true",
		})
	end)
end

local function reports_a_download_that_was()
	missing({ modes = { [PULL .. ".create"] = World.NIL } }, {
		"settle child -> true",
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
		"idle: true",
	})
end

--- Builds a system check with one answer.
local function checker(result)
	return function(w) w.deps.shared_system_check = w.callback("system_check", result) end
end

local function reports_a_shared_system_check()
	missing({ prepare = checker(false) }, {
		"settle child -> true",
		"system_check(gemma, Ollama, gemma4:e2b, <function>, <function>, {_requirement_lifecycle={adopt=<function>, is_authorized=<function>, settle=<function>}, is_current=<function>})",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(system_check_refused)",
		"=> ",
		"idle: true",
	})
	missing({ prepare = checker(World.NIL) }, {
		"settle child -> true",
		"system_check(gemma, Ollama, gemma4:e2b, <function>, <function>, {_requirement_lifecycle={adopt=<function>, is_authorized=<function>, settle=<function>}, is_current=<function>})",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(system_check_refused)",
		"=> ",
		"idle: true",
	})
	missing({ prepare = checker(World.RAISE) }, {
		"settle child -> true",
		"system_check(gemma, Ollama, gemma4:e2b, <function>, <function>, {_requirement_lifecycle={adopt=<function>, is_authorized=<function>, settle=<function>}, is_current=<function>})",
		"callback 'Ollama shared system check' raised: scripted failure [traceback].",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(system_check_refused)",
		"=> ",
		"idle: true",
	})
end

--- Lets the system check pass, then runs its download step.
local function approved(binary, expected)
	with_ready({ prepare = function(w)
		w.deps.shared_system_check = function(_, _, _, proceed) w.proceed = proceed; return true end
	end }, function(w)
		w.tasks[LIST].done(0, "")
		w.skip()
		w.binary = binary
		w.returned(w.proceed())
		w.expect(expected)
	end)
end

local function downloads_or_offers_the_runtime()
	approved({ path = "/opt/ollama" }, {
		"opaque_prelude(OLLAMA-PULL, {pac_probe_client=ollama})",
		"window.show({kind=ollama_model, model=gemma, terminal_cmd=ollama pull 'gemma4:e2b'})",
		"window.update(0, nil, nil, ollama.downloading)",
		"task 'Ollama model pull': /bin/bash {-c, OPAQUE; exec '/opt/ollama' pull 'gemma4:e2b'} (five arguments)",
		"adopt 'Ollama requirement pull'",
		"receipt.mark_start_attempted(<Ollama model pull>)",
		"start 'Ollama model pull' as 'Ollama model pull'",
		"=> true",
	})
	approved({}, {
		"offer the ollama runtime",
		"=> false",
	})
end

local function downloads_nothing_when_the_caller()
	local current = true
	with_list({ list = "", opts = { is_current = function() return current end }, prepare = function(w)
		w.deps.shared_system_check = function(_, _, _, proceed) w.proceed = proceed; return true end
	end }, function(w)
		w.skip()
		current = false
		w.returned(w.proceed())
		w.expect({
			"finish 'Ollama requirement cancellation' with a callback",
			"cancel(stale)",
			"=> false",
		})
	end)
end

local function ends_the_check_with_the_result()
	with_list({ list = "" }, function(w)
		w.tasks[PULL].done(1, "", "boom")
		w.log = { w.log[#w.log - 1], w.log[#w.log] }
		w.idle()
		w.expect({
			"cancel(process_failed)",
			"settle child -> true",
			"idle: true",
		})
	end)
	with_list({ list = "" }, function(w)
		w.tasks[PULL].done(0, "", "")
		w.skip()
		w.http.respond({ status = 200 })
		w.http.settled()
		w.idle()
		w.expect({
			"notify ollama.model_installed_title | ollama.model_ready(gemma) | success",
			"finish 'Ollama requirement success' with a callback",
			"success()",
			"settle child -> true",
			"idle: true",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama caller requirement freshness check",
			"menu_llm.ollama / Ollama daemon ready",
			"menu_llm.ollama / Ollama model-load freshness check",
			"menu_llm.ollama / Ollama model-load success",
			"menu_llm.ollama / Ollama progress prior session",
			"menu_llm.ollama / Ollama progress session",
			"menu_llm.ollama / Ollama progress session acquisition",
			"menu_llm.ollama / Ollama progress show",
			"menu_llm.ollama / Ollama progress visibility",
			"menu_llm.ollama / Ollama pull freshness check",
			"menu_llm.ollama / Ollama pull success",
			"menu_llm.ollama / Ollama readiness probe completion",
			"menu_llm.ollama / Ollama readiness probe construction",
			"menu_llm.ollama / Ollama readiness probe start",
			"menu_llm.ollama / Ollama readiness waiter freshness check",
			"menu_llm.ollama / Ollama requirement freshness check",
		})
	end)
end

local function reports_a_download_whose_caller()
	local current = true
	with_list({ list = "", opts = { is_current = function() return current end } }, function(w)
		w.skip()
		current = false
		w.returned(w.tasks[PULL].chunk(nil, "x", ""))
		w.expect({
			"finish 'Ollama requirement cancellation' with a callback",
			"cancel(stale)",
			"=> false",
		})
	end)
end

local function offers_the_runtime_for_a_direct()
	World.run(nil, function(w)
		w.returned(w.manager.install_ollama_then_pull("a", "a", nil, w.callback("cancel")))
		w.returned(w.manager.install_ollama_then_pull("a", "a", nil, w.callback("cancel"),
			{ is_current = function() return false end }))
		w.returned(w.manager.install_ollama_then_pull("a", "a", nil, nil, { is_current = function() return 1 end }))
		w.returned(w.manager.install_ollama_then_pull("a", "a", nil, w.callback("cancel"),
			{ is_current = function() error("scripted failure") end }))
		w.modes.offer = World.RAISE
		w.returned(w.manager.install_ollama_then_pull("a", "a", nil, w.callback("cancel"), {}))
		w.expect({
			"offer the ollama runtime",
			"=> false",
			"cancel(stale)",
			"=> false",
			"=> false",
			"callback 'Ollama install freshness check' raised: scripted failure [traceback].",
			"cancel(stale)",
			"=> false",
			"offer the ollama runtime",
			"error: The missing Ollama runtime notice raised: scripted failure.",
			"=> false",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama install freshness check",
			"menu_llm.ollama / Stale Ollama install cancellation",
		})
	end)
end

helpers.describe("Ollama manager: requirement model download", function()
	helpers.it("offers the runtime when Ollama vanished before the download", offers_the_runtime_when_ollama)
	helpers.it("reports a download that was refused at once", reports_a_download_that_was)
	helpers.it("reports a shared system check that refused or raised", reports_a_shared_system_check)
	helpers.it("downloads, or offers the runtime, once the system check approved", downloads_or_offers_the_runtime)
	helpers.it("downloads nothing when the caller left before the approval", downloads_nothing_when_the_caller)
	helpers.it("ends the check with the result of its download", ends_the_check_with_the_result)
	helpers.it("reports a download whose caller left as stale", reports_a_download_whose_caller)
	helpers.it("offers the runtime for a direct install request, unless it is stale", offers_the_runtime_for_a_direct)
end)
