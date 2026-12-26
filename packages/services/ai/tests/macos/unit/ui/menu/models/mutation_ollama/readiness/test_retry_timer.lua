--- tests/unit/ai/ui/menu/models/mutation_ollama/readiness/test_retry_timer.lua

--- ==============================================================================
--- MODULE: Ollama Manager Readiness Retry Timer Tests
--- DESCRIPTION:
--- Pins the timer between two probes when it is refused, early, stuck, paused
--- or doubled.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local with_timer = Runs.timed
local with_probe = Runs.probed





-- ========================================
-- ========================================
-- ======= 1/ Readiness retry timer =======
-- ========================================
-- ========================================

--- Arms the retry timer over one failed scheduler answer.
local function refused_timer(modes, expected)
	with_probe(modes, function(w)
		w.probe.done(7, "")
		w.skip()
		w.daemon.on_settled(true)
		w.idle()
		w.expect(expected)
	end)
end

local function reports_a_retry_timer_that_was()
	refused_timer({ ["timer.after"] = function(handle) return handle, false end }, {
		"timer after 0.5 s",
		"timer cancel",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(retry_timer_refused)",
		"idle: true",
	})
	refused_timer({ ["timer.after"] = function(handle) handle.timer = nil; return handle, true end }, {
		"timer after 0.5 s",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(retry_timer_refused)",
		"idle: true",
	})
	refused_timer({ ["timer.after"] = function() return nil, true end }, {
		"timer after 0.5 s",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(retry_timer_refused)",
		"idle: true",
	})
	refused_timer({ ["timer.after"] = World.RAISE }, {
		"timer after 0.5 s",
		"callback 'Ollama readiness retry timer' raised: scripted failure [traceback].",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(retry_timer_refused)",
		"idle: true",
	})
end

local function does_not_probe_from_a_timer()
	local early
	refused_timer({ ["timer.after"] = function(handle) early = handle.fn(); return handle, true end }, {
		"timer after 0.5 s",
		"timer cancel",
		"settle child -> true",
		"finish 'Ollama requirement cancellation' with a callback",
		"first.cancel(retry_timer_refused)",
		"idle: true",
	})
	helpers.assert_eq(early, false, "the early delivery")
end

local function retains_an_unarmed_timer_that_refuses()
	with_probe({
		["timer.after"] = function(handle) return handle, false end, ["timer.cancel"] = false,
	}, function(w)
		w.probe.done(7, "")
		w.skip()
		w.daemon.on_settled(true)
		w.idle()
		w.expect({
			"timer after 0.5 s",
			"timer cancel",
			"error: Ollama readiness retry timer refused cancellation; exact handle retained.",
			"timer observed",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(retry_timer_refused)",
			"idle: false",
		})
		w.settle_timer(w.timer)
		w.idle()
		w.expect({
			"settle child -> true",
			"idle: true",
		})
	end)
end

local function cancels_the_timer_of_a_paused()
	with_timer(nil, function(w)
		w.skip()
		w.returned(w.manager.pause_requirements(w.owner))
		w.idle()
		w.expect({
			"timer cancel",
			"settle child -> true",
			"settle child -> false",
			"=> true, true",
			"idle: true",
		})
		w.returned(w.timer.fn())
		w.expect({
			"=> false",
		})
	end)
end

local function retains_the_timer_of_a_paused()
	with_timer({ ["timer.cancel"] = World.RAISE }, function(w)
		w.skip()
		w.returned(w.manager.pause_requirements(w.owner))
		w.returned(w.timer.fn())
		w.idle()
		w.expect({
			"timer cancel",
			"callback 'Ollama readiness retry timer cancellation' raised: scripted failure [traceback].",
			"error: Ollama readiness retry timer refused cancellation; exact handle retained.",
			"=> false, true",
			"=> false",
			"idle: false",
		})
		w.settle_timer(w.timer)
		w.idle()
		w.returned(w.manager.pause_requirements(w.owner))
		w.expect({
			"settle child -> true",
			"idle: true",
			"=> true, false",
		})
	end)
end

local function observes_a_refused_stop_again()
	for _, refusal in ipairs({ false, World.RAISE }) do
		with_timer({ ["timer.cancel"] = false, ["timer.onSettled"] = refusal }, function(w)
			w.skip()
			w.returned(w.manager.pause_requirements(w.owner))
			w.modes["timer.onSettled"] = nil
			w.returned(w.manager.pause_requirements(w.owner))
			w.settle_timer(w.timer)
			w.idle()
			w.expect({
				"timer cancel",
				"error: Ollama readiness retry timer refused cancellation; exact handle retained.",
				"timer observed",
				"=> false, true",
				"timer cancel",
				"error: Ollama readiness retry timer refused cancellation; exact handle retained.",
				"timer observed",
				"=> false, true",
				"settle child -> true",
				"idle: true",
			})
		end)
	end
end

local function probes_once_a_timer_that_refused()
	with_timer(nil, function(w)
		w.skip()
		w.returned(w.fire(w.timer, true))
		w.expect({
			"-- timer fires",
			"=> false",
		})
		w.settle_timer(w.timer)
		w.expect({
			"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
			"probe.start()",
		})
	end)
end

local function probes_from_a_stuck_timer()
	with_timer({ ["timer.onSettled"] = false }, function(w)
		w.skip()
		w.modes["timer.onSettled"] = nil
		w.returned(w.fire(w.timer, true))
		w.settle_timer(w.timer)
		w.expect({
			"-- timer fires",
			"timer observed",
			"=> false",
			"spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}",
			"probe.start()",
		})
	end)
end

local function ends_the_wait_when_the_caller()
	local current = true
	with_timer(nil, function(w)
		w.skip()
		current = false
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
	end, { is_current = function() return current end })
end

local function abandons_the_timer_when_the_caller()
	with_probe(nil, function(w)
		w.probe.done(7, "")
		w.skip()
		w.modes["timer.after"] = function(handle)
			w.returned(w.manager.pause_requirements(w.owner))
			return handle, true
		end
		w.daemon.on_settled(true)
		w.idle()
		w.expect({
			"timer after 0.5 s",
			"=> false, true",
			"timer cancel",
			"settle child -> true",
			"idle: true",
		})
	end)
end

local function does_not_arm_a_second()
	with_timer(nil, function(w)
		w.skip()
		w.daemon.on_settled(true)
		w.idle()
		w.expect({
			"error: Ollama readiness retry refused because a timer is already owned.",
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(retry_timer_overlap)",
			"idle: true",
		})
	end)
end

local function does_not_run_a_second()
	with_timer(nil, function(w)
		w.daemon.on_acquired({ world_name = "daemon", onSettled = function() return true end,
			isSettled = function() return false end, terminate = function() return true, "settled" end })
		w.skip()
		w.returned(w.fire(w.timer))
		w.idle()
		w.expect({
			"-- timer fires",
			"error: Ollama readiness probe refused because another readiness command is still owned.",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(readiness_command_overlap)",
			"=> false",
			"idle: false",
		})
	end)
end

helpers.describe("Ollama manager: readiness retry timer", function()
	helpers.it("reports a retry timer that was not armed", reports_a_retry_timer_that_was)
	helpers.it("does not probe from a timer that fired while it was being armed", does_not_probe_from_a_timer)
	helpers.it("retains an unarmed timer that refuses its stop, until it settles", retains_an_unarmed_timer_that_refuses)
	helpers.it("cancels the timer of a paused caller", cancels_the_timer_of_a_paused)
	helpers.it("retains the timer of a paused caller until its refused stop settles", retains_the_timer_of_a_paused)
	helpers.it("observes a refused stop again when the observation was refused", observes_a_refused_stop_again)
	helpers.it("probes once a timer that refused its own stop is gone", probes_once_a_timer_that_refused)
	helpers.it("probes from a stuck timer whose first observation was refused", probes_from_a_stuck_timer)
	helpers.it("ends the wait when the caller left before the timer fired", ends_the_wait_when_the_caller)
	helpers.it("abandons the timer when the caller is paused while it is being armed", abandons_the_timer_when_the_caller)
	helpers.it("does not arm a second timer beside the first", does_not_arm_a_second)
	helpers.it("does not run a second probe beside the first", does_not_run_a_second)
end)
