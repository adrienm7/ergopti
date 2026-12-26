--- tests/unit/ai/ui/menu/models/mutation_ollama/requirements/test_late_answers.lua

--- ==============================================================================
--- MODULE: Ollama Manager Late Requirement Tests
--- DESCRIPTION:
--- Pins what a requirement check answers when its caller leaves in the middle of
--- a step, and how the download it started ends the check.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")

local LIST = "Ollama model requirement check"
local PULL = "Ollama model pull"
local HEALTHY = '{"version":"1"}'
local BROKEN = { status = 500, body = "corrupt" }

local with_ready = Runs.answered
local with_list = Runs.listed





-- ==================================
-- ==================================
-- ======= 1/ Departed Caller =======
-- ==================================
-- ==================================

--- Runs one check whose caller leaves after a number of freshness checks.
--- @param run function Runs.answered or Runs.listed.
--- @param options table Its options.
--- @param step function Sets `fresh.left`, then runs the studied step.
--- @param expected table Ordered lines.
local function departed(run, options, step, expected)
	local fresh = Runs.freshness()
	options.opts = { is_current = fresh.is_current }
	run(options, function(w)
		w.skip()
		step(w, fresh)
		w.idle()
		w.expect(expected)
	end)
end

local function runs_no_list_for_a_caller_that_left_with_the_probe()
	local fresh = Runs.freshness()
	Runs.probed(nil, function(w)
		fresh.left = 2
		w.returned(w.probe.done(0, HEALTHY))
		w.idle()
		w.expect({
			"settle child -> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
			"=> false",
			"idle: true",
		})
	end, { is_current = fresh.is_current })
end

local function owns_no_list_built_for_a_departed_caller()
	local fresh = Runs.freshness()
	Runs.probed({ [LIST .. ".create"] = function() fresh.left = 0; return true end }, function(w)
		w.returned(w.probe.done(0, HEALTHY))
		w.idle()
		w.expect({
			"settle child -> true",
			"task 'Ollama model requirement check': /opt/ollama {list}",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
			"=> false",
			"idle: true",
		})
	end, { is_current = fresh.is_current })
end

local function asks_no_system_check_for_a_departed_caller()
	local prepare = function(w) w.deps.shared_system_check = w.callback("system_check") end
	local function step(w, fresh)
		fresh.left = 0
		w.tasks[LIST].done(0, "")
	end
	departed(with_ready, { prepare = prepare }, step, {
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(stale)",
		"idle: true",
	})
end

local function downloads_nothing_for_a_caller_that_left_before_the_download()
	local function step(w, fresh)
		fresh.left = 1
		w.tasks[LIST].done(0, "")
	end
	departed(with_ready, {}, step, {
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(stale)",
		"idle: true",
	})
end

local function offers_nothing_to_a_caller_that_left_before_the_offer()
	local function step(w, fresh)
		w.binary = {}
		fresh.left = 2
		w.tasks[LIST].done(0, "")
	end
	departed(with_ready, {}, step, {
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(stale)",
		"finish 'Ollama requirement cancellation' with a callback",
		"idle: true",
	})
end

local function offers_nothing_to_a_caller_that_left_after_the_system_check()
	local prepare = function(w)
		w.deps.shared_system_check = function(_, _, _, proceed) w.proceed = proceed; return true end
	end
	local function step(w, fresh)
		w.binary = {}
		fresh.left = 1
		w.returned(w.proceed())
	end
	departed(with_list, { list = "", prepare = prepare }, step, {
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(stale)",
		"=> false",
		"idle: true",
	})
end

local function announces_no_success_to_a_caller_that_left_with_the_answer()
	local function step(w, fresh)
		fresh.left = 1
		w.http.respond({ status = 200 })
	end
	departed(with_list, {}, step, {
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(stale)",
		"idle: false",
	})
end

local function repairs_nothing_for_a_caller_that_left_with_the_notice()
	local function step(w, fresh)
		w.load_failed = true
		fresh.left = 2
		w.http.respond(BROKEN)
	end
	departed(with_list, {}, step, {
		"load_failed(500, corrupt)",
		"notify ollama.model_repair_title | ollama.model_repair(gemma) | info",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(stale)",
		"idle: false",
	})
end

helpers.describe("Ollama manager: departed requirement caller", function()
	helpers.it("runs no list for a caller that left with the probe", runs_no_list_for_a_caller_that_left_with_the_probe)
	helpers.it("owns no list built for a caller that left", owns_no_list_built_for_a_departed_caller)
	helpers.it("asks no system check for a caller that left", asks_no_system_check_for_a_departed_caller)
	helpers.it("downloads nothing for a caller that left before the download",
		downloads_nothing_for_a_caller_that_left_before_the_download)
	helpers.it("offers no runtime to a caller that left before the offer",
		offers_nothing_to_a_caller_that_left_before_the_offer)
	helpers.it("offers no runtime to a caller that left after the system check",
		offers_nothing_to_a_caller_that_left_after_the_system_check)
	helpers.it("announces no success to a caller that left with the answer",
		announces_no_success_to_a_caller_that_left_with_the_answer)
	helpers.it("repairs nothing for a caller that left with the notice",
		repairs_nothing_for_a_caller_that_left_with_the_notice)
end)





-- ====================================
-- ====================================
-- ======= 2/ Finished Download =======
-- ====================================
-- ====================================

--- Ends the download one check started.
--- @param options table Options of the check.
--- @param start function Starts the download.
--- @param code number End of the download; 0 also loads the model.
--- @param expected table Ordered lines.
local function downloaded(options, start, code, expected)
	with_list(options, function(w)
		start(w)
		w.skip()
		w.tasks[PULL].done(code, "", "boom")
		if code == 0 then w.http.respond({ status = 200 }) end
		w.expect(expected)
	end)
end

local function ends_the_check_with_its_repair()
	local function repair(w)
		w.load_failed = true
		w.http.respond(BROKEN)
	end
	downloaded({}, repair, 0, {
		"receipt.retire(<Ollama model pull>, 0)",
		"admission.push(boom)",
		"admission.finish(0)",
		"window.complete(true, gemma, nil)",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=gemma, options={num_predict=1, thinking_budget=0}, stream=false, think=think:gemma}",
		"http.onSettled()",
		"settle child -> true",
		"notify ollama.model_installed_title | ollama.model_ready(gemma) | success",
		"finish 'Ollama requirement success' with a callback",
		"success()",
	})
	downloaded({}, repair, 1, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(boom)",
		"admission.finish(1)",
		"error: The Ollama pull of gemma failed (code 1): boom.",
		"notify ollama.fail_title | ollama.download_error(gemma) | error",
		"window.complete(false, gemma, nil)",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(process_failed)",
		"settle child -> true",
	})
end

local function ends_the_check_with_its_approved_download()
	local function options()
		return { list = "", prepare = function(w)
			w.deps.shared_system_check = function(_, _, _, proceed) w.proceed = proceed; return true end
		end }
	end
	local function proceed(w) w.proceed() end
	downloaded(options(), proceed, 0, {
		"receipt.retire(<Ollama model pull>, 0)",
		"admission.push(boom)",
		"admission.finish(0)",
		"window.complete(true, gemma, nil)",
		"adopt 'Ollama requirement loadability HTTP'",
		"post http://127.0.0.1:11435/api/chat {Content-Type=application/json} {messages={{content=ok, role=user}}, model=gemma, options={num_predict=1, thinking_budget=0}, stream=false, think=think:gemma}",
		"http.onSettled()",
		"settle child -> true",
		"notify ollama.model_installed_title | ollama.model_ready(gemma) | success",
		"finish 'Ollama requirement success' with a callback",
		"success()",
	})
	downloaded(options(), proceed, 1, {
		"receipt.retire(<Ollama model pull>, 1)",
		"admission.push(boom)",
		"admission.finish(1)",
		"error: The Ollama pull of gemma failed (code 1): boom.",
		"notify ollama.fail_title | ollama.download_error(gemma) | error",
		"window.complete(false, gemma, nil)",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(process_failed)",
		"settle child -> true",
	})
end

local function guards_the_shared_system_check()
	local prepare = function(w) w.deps.shared_system_check = w.callback("system_check") end
	with_list({ list = "", prepare = prepare }, function(w)
		w.expect_labels({
			"menu_llm.ollama / Ollama caller requirement freshness check",
			"menu_llm.ollama / Ollama daemon ready",
			"menu_llm.ollama / Ollama readiness probe completion",
			"menu_llm.ollama / Ollama readiness probe construction",
			"menu_llm.ollama / Ollama readiness probe start",
			"menu_llm.ollama / Ollama readiness waiter freshness check",
			"menu_llm.ollama / Ollama requirement freshness check",
			"menu_llm.ollama / Ollama shared system check",
		})
	end)
end

local function answers_stale_for_a_download_that_ended_after_its_caller_left()
	local function step(w, fresh)
		w.window.options.on_cancel()
		fresh.left = 0
		w.tasks[PULL].done(15, "", "")
	end
	departed(with_list, { list = "" }, step, {
		"terminate 'Ollama model pull'",
		"receipt.retire(<Ollama model pull>, 15)",
		"notify ollama.cancelled_title | ollama.download_cancelled | warning",
		"window.complete(false, gemma, nil)",
		"finish 'Ollama requirement cancellation' with a callback",
		"cancel(stale)",
		"settle child -> true",
		"idle: true",
	})
end

helpers.describe("Ollama manager: requirement download end", function()
	helpers.it("ends the check with the result of its repair", ends_the_check_with_its_repair)
	helpers.it("ends the check with the result of its approved download", ends_the_check_with_its_approved_download)
	helpers.it("guards the shared system check", guards_the_shared_system_check)
	helpers.it("answers stale for a download that ended after its caller left",
		answers_stale_for_a_download_that_ended_after_its_caller_left)
end)
