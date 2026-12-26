--- tests/unit/ai/ui/menu/models/mutation_ollama/readiness/test_paused_callers.lua

--- ==============================================================================
--- MODULE: Ollama Manager Paused Readiness Tests
--- DESCRIPTION:
--- Pins which probe a paused caller stops, and what the pause waits for.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local HEALTHY = '{"version":"1"}'
local WAITER = "Ollama requirement readiness"

local with_probe = Runs.probed
local check = Runs.check





-- ==========================================
-- ==========================================
-- ======= 1/ Paused readiness caller =======
-- ==========================================
-- ==========================================

local function stops_the_probe_of_the_only()
	with_probe(nil, function(w)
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
		w.returned(w.probe.done(0, HEALTHY))
		w.expect({
			"=> false",
		})
	end)
end

local function keeps_the_probe_for_the_caller()
	with_probe(nil, function(w)
		check(w, "second")
		w.skip()
		w.returned(w.manager.pause_requirements(w.owner))
		w.idle()
		w.expect({
			"settle child -> true",
			"settle child -> false",
			"=> true, true",
			"idle: false",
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

local function stops_the_probe_once_the_last()
	with_probe(nil, function(w)
		local second = check(w, "second")
		w.manager.pause_requirements(w.owner)
		w.skip()
		w.returned(w.manager.pause_requirements(second))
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

--- Pauses the only caller of a probe whose stop does not settle.
local function unsettled(modes, expected)
	with_probe(modes, function(w)
		w.returned(w.manager.pause_requirements(w.owner))
		w.idle()
		w.returned(w.children[WAITER].pause_join())
		for _, observer in ipairs(w.probe.observers) do observer() end
		w.idle()
		w.returned(w.children[WAITER].pause_join())
		w.returned(w.manager.pause_requirements(w.owner))
		w.expect(expected)
	end)
end

local function stays_unsettled_until_a_probe()
	unsettled({ ["spawn.terminate"] = false }, {
		"probe.terminate()",
		"probe.onSettled()",
		"=> false, true",
		"idle: false",
		"probe.terminate()",
		"=> false",
		"settle child -> true",
		"idle: true",
		"=> true",
		"=> true, false",
	})
	unsettled({ ["spawn.terminate"] = World.RAISE }, {
		"probe.terminate()",
		"probe.onSettled()",
		"=> false, true",
		"idle: false",
		"probe.terminate()",
		"=> false",
		"settle child -> true",
		"idle: true",
		"=> true",
		"=> true, false",
	})
	unsettled({ ["spawn.terminate_state"] = "pending" }, {
		"probe.terminate()",
		"probe.onSettled()",
		"=> false, true",
		"idle: false",
		"probe.terminate()",
		"=> false",
		"settle child -> true",
		"idle: true",
		"=> true",
		"=> true, false",
	})
	unsettled({ ["spawn.terminate"] = false, ["spawn.isSettled"] = World.ABSENT }, {
		"probe.terminate()",
		"probe.onSettled()",
		"=> false, true",
		"idle: false",
		"probe.terminate()",
		"=> false",
		"settle child -> true",
		"idle: true",
		"=> true",
		"=> true, false",
	})
end

local function retries_the_observation_of_a_probe()
	unsettled({ ["spawn.terminate"] = false, ["spawn.onSettled"] = false }, {
		"probe.terminate()",
		"probe.onSettled()",
		"=> false, true",
		"idle: false",
		"probe.terminate()",
		"probe.onSettled()",
		"=> false",
		"settle child -> true",
		"idle: true",
		"=> true",
		"=> true, false",
	})
	unsettled({ ["spawn.terminate"] = false, ["spawn.onSettled"] = World.ABSENT }, {
		"probe.terminate()",
		"=> false, true",
		"idle: false",
		"probe.terminate()",
		"=> false",
		"idle: false",
		"probe.terminate()",
		"=> false",
		"probe.terminate()",
		"=> false, true",
	})
end

local function retains_a_probe_without_a_stop()
	unsettled({ ["spawn.terminate"] = World.ABSENT }, {
		"=> false, true",
		"idle: false",
		"=> false",
		"idle: false",
		"=> false",
		"=> false, true",
	})
end

local function settles_at_once_when_the_probe()
	unsettled({ ["spawn.isSettled"] = true }, {
		"settle child -> true",
		"settle child -> false",
		"=> true, true",
		"idle: true",
		"=> true",
		"idle: true",
		"=> true",
		"=> true, false",
	})
	unsettled({ ["spawn.terminate"] = function(handle) handle.settled = true; return false end }, {
		"probe.terminate()",
		"settle child -> true",
		"settle child -> false",
		"=> true, true",
		"idle: true",
		"=> true",
		"idle: true",
		"=> true",
		"=> true, false",
	})
	unsettled({ ["spawn.terminate"] = function(handle) handle.done(15, ""); return false end }, {
		"probe.terminate()",
		"settle child -> true",
		"settle child -> false",
		"=> true, true",
		"idle: true",
		"=> true",
		"idle: true",
		"=> true",
		"=> true, false",
	})
end

local function lets_a_new_check_refuse()
	with_probe({ ["spawn.terminate"] = false }, function(w)
		w.manager.pause_requirements(w.owner)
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
		w.skip()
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

local function ends_a_paused_daemon_start()
	with_probe(nil, function(w)
		w.probe.done(7, "")
		w.skip()
		w.returned(w.manager.pause_requirements(w.owner))
		w.returned(w.daemon.is_authorized())
		w.returned(w.daemon.on_acquired({ onSettled = function() return true end }))
		w.returned(w.daemon.on_settled(false, "startup paused"))
		w.idle()
		w.expect({
			"settle child -> true",
			"settle child -> false",
			"=> true, true",
			"=> false",
			"=> false",
			"=> ",
			"idle: true",
		})
	end)
end

helpers.describe("Ollama manager: paused readiness caller", function()
	helpers.it("stops the probe of the only caller and reports the pause as settled", stops_the_probe_of_the_only)
	helpers.it("keeps the probe for the caller that is not paused", keeps_the_probe_for_the_caller)
	helpers.it("stops the probe once the last caller is paused too", stops_the_probe_once_the_last)
	helpers.it("stays unsettled until a probe that refuses its stop has ended", stays_unsettled_until_a_probe)
	helpers.it("retries the observation of a probe that refused it", retries_the_observation_of_a_probe)
	helpers.it("retains a probe without a stop method", retains_a_probe_without_a_stop)
	helpers.it("settles at once when the probe has ended or ends inside its stop", settles_at_once_when_the_probe)
	helpers.it("lets a new check refuse, then run, after an unsettled pause", lets_a_new_check_refuse)
	helpers.it("ends a paused daemon start and refuses the daemon it acquires later", ends_a_paused_daemon_start)
end)
