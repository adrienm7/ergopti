--- tests/unit/ai/ui/menu/models/mutation_ollama/maintenance/test_warm_up_timer.lua

--- ==============================================================================
--- MODULE: Ollama Manager Cache Warm-up Timer Tests
--- DESCRIPTION:
--- Pins the zero-delay timer that fills the cache at start, and what a refused,
--- early or stuck timer leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local TIMER = "Ollama initial installed-model refresh"
local LIST = "Ollama installed-model refresh"

local with_ai_on = Runs.ai_on





-- ========================================
-- ========================================
-- ======= 1/ Initial refresh timer =======
-- ========================================
-- ========================================

local function arms_a_zero_delay_timer()
	with_ai_on(nil, function(w)
		w.create()
		w.idle()
		w.state(TIMER)
		w.expect({
			"registry {backend=Ollama, require_owned=false}",
			"create owner 'Ollama model maintenance'",
			"adopt 'Ollama initial installed-model refresh'",
			"timer after 0 s",
			"idle: false",
			"state of 'Ollama initial installed-model refresh': {acquiring=false, authorized=true, cancel_requested=false, delivery_during_acquisition=false, delivery_requested=false, delivery_seen=false, settled=false, start_committed=true}",
		})
		w.returned(w.manager.get_installed_models())
		w.expect({
			"=> {}",
		})
		w.returned(w.fire(w.timer))
		w.state(TIMER)
		w.idle()
		w.expect({
			"-- timer fires",
			"settle child -> true",
			"finish 'Ollama initial installed-model refresh terminal'",
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			"=> true",
			"state of 'Ollama initial installed-model refresh': {acquiring=false, authorized=true, cancel_requested=false, delivery_during_acquisition=false, delivery_requested=true, delivery_seen=true, settled=true, start_committed=true}",
			"idle: false",
		})
		w.returned(w.timer.fn())
		w.expect({
			"=> false",
		})
		w.returned(w.tasks[LIST].done(0, "a:1\n"))
		w.returned(w.manager.get_installed_models())
		w.idle()
		w.expect({
			"settle child -> true",
			"finish 'Ollama installed-model refresh terminal'",
			"=> true",
			"=> {a:1=true}",
			"idle: true",
		})
	end)
end

--- Fires the warm-up timer over one refused list launch.
local function refused_launch(modes, expected)
	with_ai_on(modes, function(w)
		w.create()
		w.skip()
		w.returned(w.fire(w.timer))
		w.expect(expected)
	end)
end

local function reports_the_refused_refresh_through()
	refused_launch({ [LIST .. ".create"] = World.NIL }, {
		"-- timer fires",
		"settle child -> true",
		"finish 'Ollama initial installed-model refresh terminal'",
		"task 'Ollama installed-model refresh': /opt/ollama {list}",
		"finish 'Ollama installed-model refresh construction refusal'",
		"=> false",
	})
	refused_launch({ [LIST .. ".start"] = false }, {
		"-- timer fires",
		"settle child -> true",
		"finish 'Ollama initial installed-model refresh terminal'",
		"task 'Ollama installed-model refresh': /opt/ollama {list}",
		"adopt 'Ollama installed-model refresh'",
		"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
		"settle child -> true",
		"finish 'Ollama installed-model refresh start refusal'",
		"=> false",
	})
	refused_launch({ ["adopt." .. LIST] = false }, {
		"-- timer fires",
		"settle child -> true",
		"finish 'Ollama initial installed-model refresh terminal'",
		"task 'Ollama installed-model refresh': /opt/ollama {list}",
		"adopt 'Ollama installed-model refresh'",
		"finish 'Ollama refresh adoption refusal'",
		"=> false",
	})
end

local function reports_a_refresh_its_own()
	with_ai_on(nil, function(w)
		w.modes[LIST .. ".start"] = function() w.operation.finish(nil, "test revocation"); return true end
		w.create()
		w.skip()
		w.returned(w.fire(w.timer))
		w.state(LIST)
		w.expect({
			"-- timer fires",
			"settle child -> true",
			"finish 'Ollama initial installed-model refresh terminal'",
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			"finish 'test revocation'",
			"terminate 'Ollama installed-model refresh'",
			"finish 'Ollama installed-model refresh revoked'",
			"=> false",
			"state of 'Ollama installed-model refresh': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=true, termination_accepted=true}",
		})
	end)
end

local function reports_a_missing_ollama_as()
	with_ai_on(nil, function(w)
		w.binary = {}
		w.create()
		w.skip()
		w.returned(w.fire(w.timer))
		w.expect({
			"-- timer fires",
			"settle child -> true",
			"finish 'Ollama initial installed-model refresh terminal'",
			"finish 'Ollama installed-model refresh without Ollama'",
			"debug: Installed Ollama models: none, Ollama is not installed.",
			"=> true",
		})
	end)
end

local function lists_nothing_when_the_operation()
	with_ai_on(nil, function(w)
		w.create()
		w.operation.finish(nil, "test revocation")
		w.skip()
		w.returned(w.fire(w.timer))
		w.idle()
		w.expect({
			"-- timer fires",
			"settle child -> true",
			"finish 'Ollama initial installed-model refresh terminal'",
			"=> false",
			"idle: true",
		})
	end)
end

local function waits_for_a_timer_that_fired()
	with_ai_on(nil, function(w)
		w.create()
		w.skip()
		w.returned(w.fire(w.timer, true))
		w.state(TIMER)
		w.returned(w.fire(w.timer, true))
		w.returned(w.manager.get_installed_models())
		w.expect({
			"-- timer fires",
			"timer observed",
			"=> false",
			"state of 'Ollama initial installed-model refresh': {acquiring=false, authorized=true, cancel_requested=false, delivery_during_acquisition=false, delivery_requested=true, delivery_seen=false, observer_attached=true, settled=false, start_committed=true}",
			"-- timer fires",
			"=> false",
			"=> {}",
		})
		w.settle_timer(w.timer)
		w.expect({
			"settle child -> true",
			"finish 'Ollama initial installed-model refresh terminal'",
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
		})
	end)
end

local function observes_the_stuck_timer_again()
	for _, refusal in ipairs({ false, World.RAISE }) do
		with_ai_on({ ["timer.onSettled"] = refusal }, function(w)
			w.create()
			w.skip()
			w.returned(w.fire(w.timer, true))
			w.modes["timer.onSettled"] = nil
			w.returned(w.fire(w.timer, true))
			w.settle_timer(w.timer)
			w.expect({
				"-- timer fires",
				"timer observed",
				"=> false",
				"-- timer fires",
				"timer observed",
				"=> false",
				"settle child -> true",
				"finish 'Ollama initial installed-model refresh terminal'",
				"task 'Ollama installed-model refresh': /opt/ollama {list}",
				"adopt 'Ollama installed-model refresh'",
				"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			})
		end)
	end
end

helpers.describe("Ollama manager: initial refresh timer", function()
	helpers.it("arms a zero-delay timer and lists the models when it fires", arms_a_zero_delay_timer)
	helpers.it("reports the refused refresh through the timer", reports_the_refused_refresh_through)
	helpers.it("reports a refresh its own start revoked", reports_a_refresh_its_own)
	helpers.it("reports a missing Ollama as an answered refresh", reports_a_missing_ollama_as)
	helpers.it("lists nothing when the operation ended before the timer fired", lists_nothing_when_the_operation)
	helpers.it("waits for a timer that fired but refused its stop", waits_for_a_timer_that_fired)
	helpers.it("observes the stuck timer again when the first observation was refused", observes_the_stuck_timer_again)
end)





-- ================================================
-- ================================================
-- ======= 2/ Refused initial refresh timer =======
-- ================================================
-- ================================================

local function arms_nothing_when_the_ownership()
	with_ai_on({ ["adopt." .. TIMER] = false }, function(w)
		w.create()
		w.idle()
		w.state(TIMER)
		w.expect({
			"registry {backend=Ollama, require_owned=false}",
			"create owner 'Ollama model maintenance'",
			"adopt 'Ollama initial installed-model refresh'",
			"settle child -> false",
			"finish 'Ollama initial refresh adoption refusal'",
			"idle: true",
			"state of 'Ollama initial installed-model refresh': {acquiring=false, authorized=false, cancel_requested=false, delivery_during_acquisition=false, delivery_requested=false, delivery_seen=false, settled=true, start_committed=false}",
		})
		w.manager.get_installed_models()
		w.expect({
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
		})
	end)
end

--- Creates the manager over one failed timer, then reads the cache.
local function failed_timer(after, expected)
	with_ai_on({ ["timer.after"] = after }, function(w)
		w.create()
		w.idle()
		w.manager.get_installed_models()
		w.expect(expected)
	end)
end

local function cancels_a_timer_that_did()
	failed_timer(function(handle) return handle, false end, {
		"registry {backend=Ollama, require_owned=false}",
		"create owner 'Ollama model maintenance'",
		"adopt 'Ollama initial installed-model refresh'",
		"timer after 0 s",
		"timer cancel",
		"settle child -> true",
		"finish 'Ollama initial refresh timer refusal'",
		"idle: true",
		"task 'Ollama installed-model refresh': /opt/ollama {list}",
		"adopt 'Ollama installed-model refresh'",
		"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
	})
	failed_timer(function(handle) return handle, nil end, {
		"registry {backend=Ollama, require_owned=false}",
		"create owner 'Ollama model maintenance'",
		"adopt 'Ollama initial installed-model refresh'",
		"timer after 0 s",
		"timer cancel",
		"settle child -> true",
		"finish 'Ollama initial refresh timer refusal'",
		"idle: true",
		"task 'Ollama installed-model refresh': /opt/ollama {list}",
		"adopt 'Ollama installed-model refresh'",
		"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
	})
	failed_timer(function(handle) handle.timer = nil; return handle, true end, {
		"registry {backend=Ollama, require_owned=false}",
		"create owner 'Ollama model maintenance'",
		"adopt 'Ollama initial installed-model refresh'",
		"timer after 0 s",
		"settle child -> true",
		"finish 'Ollama initial refresh timer refusal'",
		"idle: true",
		"task 'Ollama installed-model refresh': /opt/ollama {list}",
		"adopt 'Ollama installed-model refresh'",
		"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
	})
	failed_timer(function() return nil, true end, {
		"registry {backend=Ollama, require_owned=false}",
		"create owner 'Ollama model maintenance'",
		"adopt 'Ollama initial installed-model refresh'",
		"timer after 0 s",
		"settle child -> true",
		"finish 'Ollama initial refresh timer refusal'",
		"idle: true",
		"task 'Ollama installed-model refresh': /opt/ollama {list}",
		"adopt 'Ollama installed-model refresh'",
		"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
	})
	failed_timer(World.RAISE, {
		"registry {backend=Ollama, require_owned=false}",
		"create owner 'Ollama model maintenance'",
		"adopt 'Ollama initial installed-model refresh'",
		"timer after 0 s",
		"settle child -> true",
		"finish 'Ollama initial refresh timer refusal'",
		"idle: true",
		"task 'Ollama installed-model refresh': /opt/ollama {list}",
		"adopt 'Ollama installed-model refresh'",
		"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
	})
end

local function does_not_refresh_from_a_timer()
	local early
	with_ai_on({ ["timer.after"] = function(handle) early = handle.fn(); return handle, true end }, function(w)
		w.create()
		w.returned(early)
		w.state(TIMER)
		w.idle()
		w.expect({
			"registry {backend=Ollama, require_owned=false}",
			"create owner 'Ollama model maintenance'",
			"adopt 'Ollama initial installed-model refresh'",
			"timer after 0 s",
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama initial installed-model refresh terminal'",
			"finish 'Ollama initial refresh timer refusal'",
			"=> false",
			"state of 'Ollama initial installed-model refresh': {acquiring=false, authorized=false, cancel_requested=false, delivery_during_acquisition=true, delivery_requested=true, delivery_seen=true, settled=true, start_committed=false}",
			"idle: true",
		})
		w.returned(w.timer.fn())
		w.expect({
			"=> false",
		})
	end)
end

local function cancels_a_timer_armed_for_an_operation()
	with_ai_on(nil, function(w)
		w.modes["timer.after"] = function(handle)
			w.operation.finish(nil, "test revocation")
			return handle, true
		end
		w.create()
		w.idle()
		w.expect({
			"registry {backend=Ollama, require_owned=false}",
			"create owner 'Ollama model maintenance'",
			"adopt 'Ollama initial installed-model refresh'",
			"timer after 0 s",
			"finish 'test revocation'",
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama initial refresh timer refusal'",
			"idle: true",
		})
	end)
end

local function keeps_a_refused_timer_owned()
	for _, refusal in ipairs({ false, World.RAISE }) do
		with_ai_on({
			["timer.after"] = function(handle) return handle, false end, ["timer.cancel"] = refusal,
		}, function(w)
			w.create()
			w.idle()
			w.state(TIMER)
			w.returned(w.manager.get_installed_models())
			w.expect({
				"registry {backend=Ollama, require_owned=false}",
				"create owner 'Ollama model maintenance'",
				"adopt 'Ollama initial installed-model refresh'",
				"timer after 0 s",
				"timer cancel",
				"timer observed",
				"finish 'Ollama initial refresh timer refusal'",
				"idle: false",
				"state of 'Ollama initial installed-model refresh': {acquiring=false, authorized=false, cancel_requested=false, delivery_during_acquisition=false, delivery_requested=false, delivery_seen=false, observer_attached=true, settled=false, start_committed=false}",
				"=> {}",
			})
			w.settle_timer(w.timer)
			w.idle()
			w.state(TIMER)
			w.manager.get_installed_models()
			w.expect({
				"settle child -> true",
				"idle: true",
				"state of 'Ollama initial installed-model refresh': {acquiring=false, authorized=false, cancel_requested=false, delivery_during_acquisition=false, delivery_requested=false, delivery_seen=false, observer_attached=false, settled=true, start_committed=false}",
				"task 'Ollama installed-model refresh': /opt/ollama {list}",
				"adopt 'Ollama installed-model refresh'",
				"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			})
		end)
	end
end

helpers.describe("Ollama manager: refused initial refresh timer", function()
	helpers.it("arms nothing when the ownership registry refuses the timer", arms_nothing_when_the_ownership)
	helpers.it("cancels a timer that did not commit, and lets the next read refresh", cancels_a_timer_that_did)
	helpers.it("does not refresh from a timer that fired while it was being armed", does_not_refresh_from_a_timer)
	helpers.it("cancels a timer armed for an operation that ended meanwhile", cancels_a_timer_armed_for_an_operation)
	helpers.it("keeps a refused timer owned until the native timer is gone", keeps_a_refused_timer_owned)
end)
