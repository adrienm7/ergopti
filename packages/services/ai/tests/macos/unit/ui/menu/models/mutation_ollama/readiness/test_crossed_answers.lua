--- tests/unit/ai/ui/menu/models/mutation_ollama/readiness/test_crossed_answers.lua

--- ==============================================================================
--- MODULE: Ollama Manager Crossed Readiness Answers Tests
--- DESCRIPTION:
--- Pins what a readiness check does when its daemon, its timer or its caller
--- answers late, twice, or in the middle of another answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")

local HEALTHY = '{"version":"1"}'
local PROBE = "spawn /usr/bin/curl {-s, --max-time, 5, http://127.0.0.1:11435/api/version}"

local with_probe = Runs.probed
local with_timer = Runs.timed

--- Builds a daemon handle that notifies its end as the real process adapter
--- does: at once when it has already ended.
--- @param w table World.
--- @return table handle `finish()` ends the daemon; `refuses` refuses observers.
local function daemon_double(w)
	local handle = { world_name = "daemon", observers = {}, ended = false }
	function handle.onSettled(observer)
		w.note("daemon.onSettled()")
		if handle.refuses then return false end
		if handle.ended then observer() else handle.observers[#handle.observers + 1] = observer end
		return true
	end
	function handle.isSettled() return handle.ended end
	function handle.finish()
		handle.ended = true
		local observers = handle.observers
		handle.observers = {}
		for _, observer in ipairs(observers) do observer() end
	end
	return handle
end





-- ==============================================
-- ==============================================
-- ======= 1/ Daemon that ends or repeats =======
-- ==============================================
-- ==============================================

local function reads_the_probe_after_the_daemon()
	with_probe(nil, function(w)
		local daemon = daemon_double(w)
		w.probe.done(7, "")
		w.daemon.on_acquired(daemon)
		w.daemon.on_settled(true)
		w.fire(w.timer)
		w.skip()
		daemon.finish()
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

local function retains_a_daemon_acquired_inside()
	with_timer(nil, function(w)
		local daemon = daemon_double(w)
		w.modes["spawn.start"] = function(probe)
			w.returned(w.daemon.on_acquired(daemon))
			probe.settled = true
			return false
		end
		w.skip()
		w.returned(w.fire(w.timer))
		w.idle()
		daemon.finish()
		w.idle()
		w.expect({
			"-- timer fires",
			PROBE,
			"probe.start()",
			"daemon.onSettled()",
			"=> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(readiness_probe_start_refused)",
			"=> false",
			"idle: false",
			"settle child -> true",
			"idle: true",
		})
	end)
end

local function refuses_an_ended_daemon()
	with_timer(nil, function(w)
		local daemon = daemon_double(w)
		w.skip()
		w.returned(w.daemon.on_acquired(daemon))
		daemon.finish()
		w.returned(w.daemon.on_acquired(daemon))
		w.returned(w.fire(w.timer))
		w.expect({
			"daemon.onSettled()",
			"=> true",
			"daemon.onSettled()",
			"=> false",
			"-- timer fires",
			PROBE,
			"probe.start()",
			"=> true",
		})
	end)
end

local function refuses_a_published_daemon()
	with_probe(nil, function(w)
		local daemon = daemon_double(w)
		w.probe.done(7, "")
		w.skip()
		w.returned(w.daemon.on_acquired(daemon))
		w.daemon.on_settled(true)
		daemon.refuses = true
		w.returned(w.daemon.on_acquired(daemon))
		w.expect({
			"daemon.onSettled()",
			"=> true",
			"timer after 0.5 s",
			"timer observed",
			"daemon.onSettled()",
			"=> false",
		})
	end)
end

helpers.describe("Ollama manager: daemon that ends or repeats itself", function()
	helpers.it("reads the healthy probe although the published daemon ended meanwhile", reads_the_probe_after_the_daemon)
	helpers.it("retains a daemon acquired inside a refused probe start until it ends", retains_a_daemon_acquired_inside)
	helpers.it("refuses a daemon that has ended, and still probes", refuses_an_ended_daemon)
	helpers.it("refuses a published daemon whose end can no longer be observed", refuses_a_published_daemon)
end)





-- =================================================
-- =================================================
-- ======= 2/ Timer that settles and refuses =======
-- =================================================
-- =================================================

local function drops_a_timer_that_settled()
	with_timer(nil, function(w)
		w.modes["timer.cancel"] = function(handle) w.settle_timer(handle); return false end
		w.skip()
		w.returned(w.manager.pause_requirements(w.owner))
		w.idle()
		w.expect({
			"timer cancel",
			"settle child -> true",
			"error: Ollama readiness retry timer refused cancellation; exact handle retained.",
			"settle child -> false",
			"=> true, true",
			"idle: true",
		})
	end)
end

local function drops_a_due_timer_that_settled()
	with_timer(nil, function(w)
		w.fire(w.timer, true)
		w.modes["timer.cancel"] = function(handle) w.settle_timer(handle); return false end
		w.skip()
		w.returned(w.manager.pause_requirements(w.owner))
		w.idle()
		w.expect({
			"timer cancel",
			"settle child -> true",
			"error: Ollama readiness retry timer refused cancellation; exact handle retained.",
			"settle child -> false",
			"=> true, true",
			"idle: true",
		})
	end)
end

local function answers_false_to_a_paused_timer()
	with_timer({ ["timer.cancel"] = false, ["timer.onSettled"] = false }, function(w)
		w.manager.pause_requirements(w.owner)
		w.skip()
		w.returned(w.fire(w.timer))
		w.idle()
		w.expect({
			"-- timer fires",
			"settle child -> true",
			"=> false",
			"idle: true",
		})
	end)
end

helpers.describe("Ollama manager: retry timer that settles and refuses", function()
	helpers.it("does not observe again a timer that settled inside its refused stop", drops_a_timer_that_settled)
	helpers.it("does not observe again a due timer that settled inside its refused stop", drops_a_due_timer_that_settled)
	helpers.it("answers false to the timer of a paused caller, and lets it go", answers_false_to_a_paused_timer)
end)





-- ======================================================
-- ======================================================
-- ======= 3/ Failed probe that cannot be retried =======
-- ======================================================
-- ======================================================

local function answers_false_when_the_caller()
	local fresh = Runs.freshness()
	with_timer(nil, function(w)
		w.fire(w.timer)
		w.skip()
		fresh.left = 1
		w.returned(w.probe.done(7, ""))
		w.idle()
		w.expect({
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(stale)",
			"settle child -> true",
			"=> false",
			"idle: true",
		})
	end, { is_current = fresh.is_current })
end

local function answers_false_when_the_timer()
	with_timer(nil, function(w)
		w.fire(w.timer)
		w.skip()
		w.modes["timer.after"] = function(handle) return handle, false end
		w.returned(w.probe.done(7, ""))
		w.idle()
		w.expect({
			"timer after 0.5 s",
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(retry_timer_refused)",
			"=> false",
			"idle: true",
		})
	end)
end

local function answers_false_when_a_timer()
	local publish
	with_timer(nil, function(w)
		w.fire(w.timer)
		w.skip()
		publish = function()
			publish = nil
			w.daemon.on_settled(true)
		end
		w.returned(w.probe.done(7, ""))
		w.idle()
		w.expect({
			"timer after 0.5 s",
			"timer observed",
			"error: Ollama readiness retry refused because a timer is already owned.",
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama requirement cancellation' with a callback",
			"first.cancel(retry_timer_overlap)",
			"=> false",
			"idle: true",
		})
	end, { is_current = function()
		if publish then publish() end
		return true
	end })
end

helpers.describe("Ollama manager: failed probe that cannot be retried", function()
	helpers.it("answers false when the caller left before the retry was armed", answers_false_when_the_caller)
	helpers.it("answers false when the next retry timer is refused", answers_false_when_the_timer)
	helpers.it("answers false when a repeated publication already armed a retry", answers_false_when_a_timer)
end)
