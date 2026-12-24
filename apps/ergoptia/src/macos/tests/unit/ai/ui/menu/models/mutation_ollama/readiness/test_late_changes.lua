--- tests/unit/ai/ui/menu/models/mutation_ollama/readiness/test_late_changes.lua

--- ==============================================================================
--- MODULE: Ollama Manager Late Readiness Changes Tests
--- DESCRIPTION:
--- Pins what a caller is told when it leaves in the middle of one readiness
--- step.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama_world")

local HEALTHY = '{"version":"1"}'
local WAITER = "Ollama requirement readiness"

local with_timer = Runs.timed
local with_probe = Runs.probed
local check = Runs.check





-- ========================================================
-- ========================================================
-- ======= 1/ Readiness that changes under a caller =======
-- ========================================================
-- ========================================================

--- Builds a freshness predicate that turns false after a number of answers.
--- @return table fresh `left` answers remain; nil means always current.
local function freshness()
	local fresh = {}
	function fresh.is_current()
		if fresh.left == nil then return true end
		fresh.left = fresh.left - 1
		return fresh.left >= 0
	end
	return fresh
end

local function starts_no_probe_for_a_caller()
	World.run(nil, function(w)
		local fresh = freshness()
		fresh.left = 1
		check(w, "first", { is_current = fresh.is_current })
		w.idle()
		w.expect({
			"create owner 'first'",
			"debug: Checking Ollama requirements for a:1…",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
			"finish 'Ollama requirement cancellation' with a callback",
			"=> false",
			"idle: true",
		})
	end)
end

local function answers_stale_to_a_caller()
	local fresh = freshness()
	with_probe(nil, function(w)
		fresh.left = 1
		w.returned(w.probe.done(0, HEALTHY))
		w.idle()
		w.expect({
			"settle child -> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
			"=> true",
			"idle: true",
		})
	end, { is_current = fresh.is_current })
end

local function answers_stale_to_a_caller_that_left()
	local fresh = freshness()
	with_probe(nil, function(w)
		w.probe.done(7, "")
		w.skip()
		fresh.left = 0
		w.daemon.on_settled(false, "daemon refused")
		w.expect({
			"notify ollama.fail_title | ollama.daemon_fail | error",
			"settle child -> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama caller requirement freshness check",
			"menu_llm.ollama / Ollama daemon failure",
			"menu_llm.ollama / Ollama readiness probe completion",
			"menu_llm.ollama / Ollama readiness probe construction",
			"menu_llm.ollama / Ollama readiness probe start",
			"menu_llm.ollama / Ollama readiness waiter freshness check",
			"menu_llm.ollama / Ollama requirement freshness check",
		})
	end, { is_current = fresh.is_current })
end

local function arms_no_retry_for_a_caller()
	local fresh = freshness()
	with_probe(nil, function(w)
		w.probe.done(7, "")
		w.skip()
		fresh.left = 1
		w.daemon.on_settled(true)
		w.idle()
		w.expect({
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
			"settle child -> true",
			"idle: true",
		})
	end, { is_current = fresh.is_current })
end

local function runs_no_probe_for_a_caller()
	local fresh = freshness()
	with_timer(nil, function(w)
		w.skip()
		fresh.left = 1
		w.returned(w.fire(w.timer))
		w.idle()
		w.expect({
			"-- timer fires",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
			"settle child -> true",
			"=> false",
			"idle: true",
		})
	end, { is_current = fresh.is_current })
end

local function refuses_a_daemon_acquired_for_a_caller()
	local fresh = freshness()
	with_probe(nil, function(w)
		w.probe.done(7, "")
		w.skip()
		fresh.left = 0
		w.returned(w.daemon.on_acquired({ onSettled = function() return true end }))
		w.expect({
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
			"settle child -> true",
			"=> false",
		})
	end, { is_current = fresh.is_current })
end

local function frees_the_probe_slot_when_the_acquired()
	with_probe(nil, function(w)
		w.probe.done(7, "")
		w.daemon.on_acquired({ onSettled = function() return true end })
		w.daemon.on_settled(true)
		w.skip()
		w.returned(w.fire(w.timer))
		w.returned(w.timer.fn())
		w.returned(w.probe.done(0, '"version":"1"'))
		w.idle()
		w.expect({
			"-- timer fires",
			"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
			"probe.start()",
			"=> true",
			"=> false",
			"settle child -> true",
			"task 'Ollama model requirement check': /opt/ollama {list}",
			"adopt 'Ollama model-list requirement'",
			"start 'Ollama model requirement check' as 'Ollama model requirement check'",
			"=> true",
			"idle: false",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama caller requirement freshness check",
			"menu_llm.ollama / Ollama daemon ready",
			"menu_llm.ollama / Ollama readiness probe completion",
			"menu_llm.ollama / Ollama readiness probe construction",
			"menu_llm.ollama / Ollama readiness probe start",
			"menu_llm.ollama / Ollama readiness retry timer",
			"menu_llm.ollama / Ollama readiness waiter freshness check",
			"menu_llm.ollama / Ollama requirement freshness check",
		})
	end)
end

local function ends_a_paused_caller_whose()
	with_timer({ ["timer.cancel"] = false }, function(w)
		w.skip()
		w.returned(w.fire(w.timer, true))
		w.returned(w.manager.pause_requirements(w.owner))
		w.settle_timer(w.timer)
		w.idle()
		w.expect({
			"-- timer fires",
			"=> false",
			"timer cancel",
			"error: Ollama readiness retry timer refused cancellation; exact handle retained.",
			"=> false, true",
			"settle child -> true",
			"idle: true",
		})
		w.expect_labels({
			"menu_llm.ollama / Ollama caller requirement freshness check",
			"menu_llm.ollama / Ollama readiness probe completion",
			"menu_llm.ollama / Ollama readiness probe construction",
			"menu_llm.ollama / Ollama readiness probe start",
			"menu_llm.ollama / Ollama readiness retry timer",
			"menu_llm.ollama / Ollama readiness retry timer cancellation",
			"menu_llm.ollama / Ollama readiness waiter freshness check",
			"menu_llm.ollama / Ollama requirement freshness check",
		})
	end)
end

local function retains_a_probe_that_reports()
	with_probe({ ["spawn.terminate"] = false, ["spawn.terminate_state"] = "settled" }, function(w)
		w.returned(w.manager.pause_requirements(w.owner))
		w.idle()
		w.returned(w.probe.done(0, HEALTHY))
		w.idle()
		w.probe.observers[1]()
		w.idle()
		w.expect({
			"probe.terminate()",
			"probe.onSettled()",
			"=> false, true",
			"idle: false",
			"=> false",
			"idle: false",
			"settle child -> true",
			"idle: true",
		})
	end)
end

local function does_not_keep_the_probe()
	with_probe(nil, function(w)
		w.modes["adopt." .. WAITER] = false
		check(w, "second")
		w.state(WAITER)
		w.modes["adopt." .. WAITER] = nil
		w.skip()
		w.returned(w.manager.pause_requirements(w.owner))
		w.idle()
		w.expect({
			"probe.terminate()",
			"probe.onSettled()",
			"settle child -> true",
			"settle child -> false",
			"=> true, true",
			"idle: true",
		})
	end)
end

local function records_the_refused_caller_as()
	World.run({ modes = { ["adopt." .. WAITER] = false } }, function(w)
		check(w, "first")
		w.skip()
		w.state(WAITER)
		w.expect({
			"state of 'Ollama requirement readiness': {reports_unreachable=false, requirement_registered=false, terminal_sent=true}",
		})
	end)
end

local function tells_the_caller_that_left()
	local fresh = freshness()
	with_probe(nil, function(w)
		check(w, "second", { is_current = fresh.is_current })
		w.skip()
		fresh.left = 0
		w.returned(w.manager.pause_requirements(w.owner))
		w.idle()
		w.expect({
			"finish 'Ollama requirement cancellation' with a callback",
			"second.cancel(script_paused)",
			"probe.terminate()",
			"probe.onSettled()",
			"settle child -> true",
			"settle child -> true",
			"settle child -> false",
			"=> true, true",
			"idle: true",
		})
	end)
end

helpers.describe("Ollama manager: readiness that changes under a caller", function()
	helpers.it("starts no probe for a caller that left between its check and the probe", starts_no_probe_for_a_caller)
	helpers.it("answers stale to a caller that left while the healthy probe was read", answers_stale_to_a_caller)
	helpers.it("answers stale to a caller that left before the daemon start failed", answers_stale_to_a_caller_that_left)
	helpers.it("arms no retry for a caller that left while the daemon was published", arms_no_retry_for_a_caller)
	helpers.it("runs no probe for a caller that left while its retry was delivered", runs_no_probe_for_a_caller)
	helpers.it("refuses a daemon acquired for a caller that left", refuses_a_daemon_acquired_for_a_caller)
	helpers.it("frees the probe slot when the acquired daemon is published", frees_the_probe_slot_when_the_acquired)
	helpers.it("ends a paused caller whose stuck timer had already asked for a probe", ends_a_paused_caller_whose)
	helpers.it("retains a probe that reports a settled stop it did not accept", retains_a_probe_that_reports)
	helpers.it("does not keep the probe for a caller it had refused", does_not_keep_the_probe)
	helpers.it("records the refused caller as answered and unregistered", records_the_refused_caller_as)
	helpers.it("tells the caller that left why the probe it shared was stopped", tells_the_caller_that_left)
end)
