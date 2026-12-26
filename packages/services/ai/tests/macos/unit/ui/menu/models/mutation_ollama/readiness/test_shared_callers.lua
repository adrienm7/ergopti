--- tests/unit/ai/ui/menu/models/mutation_ollama/readiness/test_shared_callers.lua

--- ==============================================================================
--- MODULE: Ollama Manager Shared Readiness Tests
--- DESCRIPTION:
--- Pins how several callers share one probe, one start and one failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local HEALTHY = '{"version":"1"}'
local WAITER = "Ollama requirement readiness"

local with_probe = Runs.probed
local check = Runs.check





-- ===================================
-- ===================================
-- ======= 1/ Shared readiness =======
-- ===================================
-- ===================================

local function answers_every_caller_of_one_probe()
	with_probe(nil, function(w)
		check(w, "second")
		w.expect({
			"create owner 'second'",
			"debug: Checking Ollama requirements for a:1…",
			"adopt 'Ollama requirement readiness'",
			"=> true",
		})
		w.returned(w.probe.done(0, HEALTHY))
		w.expect({
			"settle child -> true",
			"settle child -> true",
			"task 'Ollama model requirement check': /opt/ollama {list}",
			"adopt 'Ollama model-list requirement'",
			"start 'Ollama model requirement check' as 'Ollama model requirement check'",
			"task 'Ollama model requirement check': /opt/ollama {list}",
			"adopt 'Ollama model-list requirement'",
			"start 'Ollama model requirement check' as 'Ollama model requirement check'",
			"=> true",
		})
	end)
end

local function answers_the_caller_that_left()
	local current = true
	with_probe(nil, function(w)
		check(w, "second")
		w.skip()
		current = false
		w.returned(w.probe.done(0, HEALTHY))
		w.expect({
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
			"settle child -> true",
			"settle child -> true",
			"task 'Ollama model requirement check': /opt/ollama {list}",
			"adopt 'Ollama model-list requirement'",
			"start 'Ollama model requirement check' as 'Ollama model requirement check'",
			"=> true",
		})
	end, { is_current = function() return current end })
end

local function refuses_a_caller_that_is_not_current()
	World.run(nil, function(w)
		check(w, "first", { is_current = function() return false end })
		check(w, "second", { is_current = function() return 1 end })
		check(w, "third", { is_current = function() error("scripted failure") end })
		w.idle()
		w.expect({
			"create owner 'first'",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
			"=> false",
			"create owner 'second'",
			"finish 'Ollama requirement cancellation' with a callback",
			"second.cancel(stale)",
			"=> false",
			"create owner 'third'",
			"callback 'Ollama caller requirement freshness check' raised: scripted failure [traceback].",
			"finish 'Ollama requirement cancellation' with a callback",
			"third.cancel(stale)",
			"=> false",
			"idle: true",
		})
	end)
end

local function notifies_a_failure_unless_every()
	with_probe(nil, function(w)
		check(w, "second")
		w.probe.done(7, "")
		w.skip()
		w.daemon.on_settled(false)
		w.expect({
			"notify ollama.fail_title | ollama.daemon_fail | error",
			"settle child -> true",
			"settle child -> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(ollama_unreachable, restart_failed)",
			"finish 'Ollama requirement cancellation' with a callback",
			"second.cancel(ollama_unreachable, restart_failed)",
		})
	end, { reports_unreachable = true })
end

local function lets_a_caller_start_the_next()
	World.run({ modes = { ["daemon.accept"] = false } }, function(w)
		local owner = w.manager.create_requirement_owner("first")
		w.manager.check_requirements("a:1", nil, function(reason)
			w.note("first.cancel(%s)", tostring(reason))
			check(w, "second")
		end, { requirement_owner = owner })
		w.skip()
		w.probe.done(7, "")
		w.expect({
			"notify ollama.starting_title | ollama.service_stopped | info",
			"daemon.ensure_running()",
			"settle child -> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(restart_refused)",
			"create owner 'second'",
			"debug: Checking Ollama requirements for a:1…",
			"adopt 'Ollama requirement readiness'",
			"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
			"probe.start()",
			"=> true",
		})
	end)
end

local function reports_a_daemon_start_that_was()
	with_probe({ ["daemon.accept"] = World.NIL }, function(w)
		w.returned(w.probe.done(7, ""))
		w.idle()
		w.expect({
			"notify ollama.starting_title | ollama.service_stopped | info",
			"daemon.ensure_running()",
			"settle child -> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(restart_refused)",
			"=> false",
			"idle: true",
		})
	end)
	with_probe({ ["daemon.accept"] = World.RAISE }, function(w)
		w.returned(w.probe.done(7, ""))
		w.idle()
		w.expect({
			"notify ollama.starting_title | ollama.service_stopped | info",
			"daemon.ensure_running()",
			"callback 'Ollama readiness probe completion' raised: scripted failure [traceback].",
			"settle child -> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(Ollama readiness probe_callback_failed)",
			"=> false",
			"idle: true",
		})
	end)
end

local function does_not_answer_twice_when_the_refused()
	with_probe({ ["daemon.accept"] = function(options)
		options.on_settled(false, "startup paused")
		return false
	end }, function(w)
		w.returned(w.probe.done(7, ""))
		w.expect({
			"notify ollama.starting_title | ollama.service_stopped | info",
			"daemon.ensure_running()",
			"notify ollama.fail_title | ollama.daemon_fail | error",
			"settle child -> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(startup paused)",
			"=> false",
		})
	end)
end

local function refuses_a_first_or_joining()
	World.run({ modes = { ["adopt." .. WAITER] = false } }, function(w)
		check(w, "first")
		w.idle()
		w.expect({
			"create owner 'first'",
			"debug: Checking Ollama requirements for a:1…",
			"adopt 'Ollama requirement readiness'",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(requirement_owner_adoption_refused)",
			"finish 'Ollama requirement cancellation' with a callback",
			"=> false",
			"idle: true",
		})
	end)
	with_probe(nil, function(w)
		w.modes["adopt." .. WAITER] = false
		check(w, "second")
		w.modes["adopt." .. WAITER] = nil
		w.expect({
			"create owner 'second'",
			"debug: Checking Ollama requirements for a:1…",
			"adopt 'Ollama requirement readiness'",
			"finish 'Ollama requirement cancellation' with a callback",
			"second.cancel(requirement_owner_adoption_refused)",
			"finish 'Ollama requirement cancellation' with a callback",
			"=> false",
		})
		w.returned(w.probe.done(0, HEALTHY))
		w.expect({
			"settle child -> true",
			"task 'Ollama model requirement check': /opt/ollama {list}",
			"adopt 'Ollama model-list requirement'",
			"start 'Ollama model requirement check' as 'Ollama model requirement check'",
			"=> true",
		})
	end)
end

helpers.describe("Ollama manager: shared readiness", function()
	helpers.it("answers every caller of one probe, in order", answers_every_caller_of_one_probe)
	helpers.it("answers the caller that left as stale and serves the other", answers_the_caller_that_left)
	helpers.it("refuses a caller that is not current before any probe", refuses_a_caller_that_is_not_current)
	helpers.it("notifies a failure unless every caller reports it", notifies_a_failure_unless_every)
	helpers.it("lets a caller start the next check from inside its own failure", lets_a_caller_start_the_next)
	helpers.it("reports a daemon start that was refused or raised", reports_a_daemon_start_that_was)
	helpers.it("does not answer twice when the refused start had already settled", does_not_answer_twice_when_the_refused)
	helpers.it("refuses a first or joining caller the registry will not adopt", refuses_a_first_or_joining)
end)
