--- tests/unit/ai/ui/menu/models/mutation_ollama/readiness/test_probe.lua

--- ==============================================================================
--- MODULE: Ollama Manager Readiness Probe Tests
--- DESCRIPTION:
--- Pins the probe every action waits on, and the probe kept while its cleanup
--- is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local HEALTHY = '{"version":"1"}'
local WAITER = "Ollama requirement readiness"

local check = Runs.check
local with_probe = Runs.probed





-- ==================================
-- ==================================
-- ======= 1/ Readiness probe =======
-- ==================================
-- ==================================

local function asks_the_configured_endpoint_for_its_version()
	World.run({ modes = { origin = "http://127.0.0.1:12000" } }, function(w)
		check(w, "first")
		w.state(WAITER)
		w.expect({
			"create owner 'first'",
			"debug: Checking Ollama requirements for a:1…",
			"adopt 'Ollama requirement readiness'",
			"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:12000/api/version}",
			"probe.start()",
			"=> true",
			"state of 'Ollama requirement readiness': {reports_unreachable=false, requirement_registered=true, terminal_sent=false}",
		})
		w.returned(w.probe.done(0, HEALTHY))
		w.state(WAITER)
		w.expect({
			"settle child -> true",
			"task 'Ollama model requirement check': /opt/ollama {list}",
			"adopt 'Ollama model-list requirement'",
			"start 'Ollama model requirement check' as 'Ollama model requirement check'",
			"=> true",
			"state of 'Ollama requirement readiness': {reports_unreachable=false, requirement_registered=false, terminal_sent=true}",
		})
		w.returned(w.probe.done(0, HEALTHY))
		w.expect({
			"=> false",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama caller requirement freshness check",
			"menu_llm.ollama / Ollama daemon ready",
			"menu_llm.ollama / Ollama readiness probe completion",
			"menu_llm.ollama / Ollama readiness probe construction",
			"menu_llm.ollama / Ollama readiness probe start",
			"menu_llm.ollama / Ollama readiness waiter freshness check",
			"menu_llm.ollama / Ollama requirement freshness check",
		})
	end)
end

--- Settles the first probe with an answer that proves no Ollama.
local function unhealthy(code, stdout, expected)
	with_probe(nil, function(w)
		w.returned(w.probe.done(code, stdout))
		w.expect(expected)
	end)
end

local function starts_the_daemon_when_the_answer()
	unhealthy(7, HEALTHY, {
		"notify ollama.starting_title | ollama.service_stopped | info",
		"daemon.ensure_running()",
		"=> true",
	})
	unhealthy(0, nil, {
		"notify ollama.starting_title | ollama.service_stopped | info",
		"daemon.ensure_running()",
		"=> true",
	})
	unhealthy(0, "<html>", {
		"notify ollama.starting_title | ollama.service_stopped | info",
		"daemon.ensure_running()",
		"=> true",
	})
end

--- Starts a check whose probe cannot be built.
local function unbuilt(handle, expected)
	World.run({ modes = { ["spawn.handle"] = handle } }, function(w)
		check(w, "first")
		w.idle()
		w.expect(expected)
	end)
end

local function reports_a_probe_that_could()
	unbuilt(World.NIL, {
		"create owner 'first'",
		"debug: Checking Ollama requirements for a:1…",
		"adopt 'Ollama requirement readiness'",
		"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(readiness_probe_start_refused)",
		"finish 'Ollama requirement cancellation' with a callback",
		"=> false",
		"idle: true",
	})
	unbuilt(World.RAISE, {
		"create owner 'first'",
		"debug: Checking Ollama requirements for a:1…",
		"adopt 'Ollama requirement readiness'",
		"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
		"callback 'Ollama readiness probe construction' raised: scripted failure [traceback].",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(readiness_probe_start_refused)",
		"finish 'Ollama requirement cancellation' with a callback",
		"=> false",
		"idle: true",
	})
	unbuilt("text", {
		"create owner 'first'",
		"debug: Checking Ollama requirements for a:1…",
		"adopt 'Ollama requirement readiness'",
		"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(readiness_probe_start_refused)",
		"finish 'Ollama requirement cancellation' with a callback",
		"=> false",
		"idle: true",
	})
	unbuilt({}, {
		"create owner 'first'",
		"debug: Checking Ollama requirements for a:1…",
		"adopt 'Ollama requirement readiness'",
		"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(readiness_probe_start_refused)",
		"finish 'Ollama requirement cancellation' with a callback",
		"=> false",
		"idle: true",
	})
end

--- Starts a check whose probe start is refused.
local function refused_start(modes, expected)
	World.run({ modes = modes }, function(w)
		check(w, "first")
		w.idle()
		for _, observer in ipairs(w.probe.observers) do observer() end
		w.idle()
		w.returned(w.probe.done(0, HEALTHY))
		w.expect(expected)
	end)
end

local function releases_a_refused_probe_that_is_settled()
	refused_start({ ["spawn.start"] = false, ["spawn.isSettled"] = true }, {
		"create owner 'first'",
		"debug: Checking Ollama requirements for a:1…",
		"adopt 'Ollama requirement readiness'",
		"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
		"probe.start()",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(readiness_probe_start_refused)",
		"finish 'Ollama requirement cancellation' with a callback",
		"=> false",
		"idle: true",
		"idle: true",
		"=> false",
	})
	refused_start({ ["spawn.start"] = false }, {
		"create owner 'first'",
		"debug: Checking Ollama requirements for a:1…",
		"adopt 'Ollama requirement readiness'",
		"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
		"probe.start()",
		"probe.onSettled()",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(readiness_probe_start_refused)",
		"finish 'Ollama requirement cancellation' with a callback",
		"=> false",
		"idle: false",
		"settle child -> true",
		"idle: true",
		"=> false",
	})
	refused_start({ ["spawn.start"] = World.RAISE, ["spawn.isSettled"] = World.ABSENT }, {
		"create owner 'first'",
		"debug: Checking Ollama requirements for a:1…",
		"adopt 'Ollama requirement readiness'",
		"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
		"probe.start()",
		"callback 'Ollama readiness probe start' raised: scripted failure [traceback].",
		"probe.onSettled()",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(readiness_probe_start_refused)",
		"finish 'Ollama requirement cancellation' with a callback",
		"=> false",
		"idle: false",
		"settle child -> true",
		"idle: true",
		"=> false",
	})
end

local function releases_a_retained_probe_once()
	World.run({ modes = { ["spawn.start"] = false } }, function(w)
		check(w, "first")
		w.skip()
		check(w, "second")
		w.expect({
			"create owner 'second'",
			"debug: Checking Ollama requirements for a:1…",
			"finish 'Ollama requirement cancellation' with a callback",
			"second.cancel(prior_readiness_unsettled)",
			"finish 'Ollama requirement cancellation' with a callback",
			"=> false",
		})
		w.probe.observers[1]()
		w.idle()
		w.expect({
			"settle child -> true",
			"idle: true",
		})
		w.modes["spawn.start"] = nil
		check(w, "third")
		w.expect({
			"create owner 'third'",
			"debug: Checking Ollama requirements for a:1…",
			"adopt 'Ollama requirement readiness'",
			"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
			"probe.start()",
			"=> true",
		})
	end)
end

local function buffers_the_first_answer_that_arrives()
	World.run({ modes = { ["spawn.start"] = function(handle)
		handle.early = handle.done(0, HEALTHY)
		handle.done(7, "")
		return true
	end } }, function(w)
		check(w, "first")
		w.returned(w.probe.early)
		w.expect({
			"create owner 'first'",
			"debug: Checking Ollama requirements for a:1…",
			"adopt 'Ollama requirement readiness'",
			"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
			"probe.start()",
			"settle child -> true",
			"task 'Ollama model requirement check': /opt/ollama {list}",
			"adopt 'Ollama model-list requirement'",
			"start 'Ollama model requirement check' as 'Ollama model requirement check'",
			"=> true",
			"=> true",
		})
	end)
end

local function drops_an_answer_that_arrived()
	World.run({ modes = { ["spawn.isSettled"] = true, ["spawn.start"] = function(handle)
		handle.done(0, HEALTHY)
		return false
	end } }, function(w)
		check(w, "first")
		w.expect({
			"create owner 'first'",
			"debug: Checking Ollama requirements for a:1…",
			"adopt 'Ollama requirement readiness'",
			"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
			"probe.start()",
			"settle child -> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(readiness_probe_start_refused)",
			"finish 'Ollama requirement cancellation' with a callback",
			"=> false",
		})
	end)
end

local function answers_a_caller_that_is_no_longer()
	local current = true
	with_probe(nil, function(w)
		current = false
		w.returned(w.probe.done(0, HEALTHY))
		w.idle()
		w.expect({
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
			"settle child -> true",
			"=> false",
			"idle: true",
		})
	end, { is_current = function() return current end })
end

helpers.describe("Ollama manager: readiness probe", function()
	helpers.it("asks the configured endpoint for its version, then hands over", asks_the_configured_endpoint_for_its_version)
	helpers.it("starts the daemon when the answer is not Ollama's", starts_the_daemon_when_the_answer)
	helpers.it("reports a probe that could not be built", reports_a_probe_that_could)
	helpers.it("releases a refused probe that is settled and retains one that is not", releases_a_refused_probe_that_is_settled)
	helpers.it("releases a retained probe once it settles", releases_a_retained_probe_once)
	helpers.it("buffers the first answer that arrives before the start committed", buffers_the_first_answer_that_arrives)
	helpers.it("drops an answer that arrived inside a refused start", drops_an_answer_that_arrived)
	helpers.it("answers a caller that is no longer current as stale", answers_a_caller_that_is_no_longer)
end)
