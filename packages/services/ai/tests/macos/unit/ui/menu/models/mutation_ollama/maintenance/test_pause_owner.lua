--- tests/unit/ai/ui/menu/models/mutation_ollama/maintenance/test_pause_owner.lua

--- ==============================================================================
--- MODULE: Ollama Manager Maintenance Pause Owner Tests
--- DESCRIPTION:
--- Pins when a paused script may start model maintenance again, and what a
--- pause waits for.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")
local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local TIMER = "Ollama initial installed-model refresh"
local LIST = "Ollama installed-model refresh"

local with_ai_on = Runs.ai_on
local with_control = Runs.controlled





-- ================================================
-- ================================================
-- ======= 1/ Model maintenance pause owner =======
-- ================================================
-- ================================================

local function settles_a_pending_timer_stays()
	with_control({}, function(w)
		w.create()
		w.expect({
			"registry {backend=Ollama, require_owned=true}",
			"create owner 'Ollama model maintenance'",
			"register pause owner 'ollama_model_maintenance'",
			"adopt 'Ollama initial installed-model refresh'",
			"timer after 0 s",
		})
		w.returned(w.pause_owner.pause())
		w.state(TIMER)
		w.idle()
		w.expect({
			"timer cancel",
			"settle child -> true",
			"settle child -> false",
			"=> true",
			"state of 'Ollama initial installed-model refresh': {acquiring=false, authorized=false, cancel_requested=false, delivery_during_acquisition=false, delivery_requested=false, delivery_seen=false, settled=true, start_committed=true}",
			"idle: true",
		})
		w.returned(w.manager.get_installed_models())
		w.expect({
			"debug: Ollama installed-model refresh rejected by model-maintenance pause admission.",
			"=> {}",
		})
		w.returned(w.pause_owner.resume())
		w.returned(w.manager.get_installed_models())
		w.expect({
			"=> true",
			"task 'Ollama installed-model refresh': /opt/ollama {list}",
			"adopt 'Ollama installed-model refresh'",
			"start 'Ollama installed-model refresh' as 'Ollama installed-model refresh'",
			"=> {}",
		})
	end)
end

local function refuses_to_resume_before_a_pause()
	with_control({ enabled = false }, function(w)
		w.create()
		w.skip()
		w.returned(w.pause_owner.resume())
		w.returned(w.pause_owner.pause())
		w.returned(w.pause_owner.resume())
		w.returned(w.pause_owner.resume())
		w.expect({
			"=> false",
			"=> true",
			"=> true",
			"=> false",
		})
	end)
end

local function pauses_only_once_a_refused()
	with_control({ modes = { ["timer.cancel"] = false } }, function(w)
		w.create()
		w.skip()
		w.returned(w.pause_owner.pause())
		w.returned(w.pause_owner.resume())
		w.returned(w.pause_owner.pause())
		w.expect({
			"timer cancel",
			"timer observed",
			"=> false",
			"=> false",
			"timer cancel",
			"=> false",
		})
		w.settle_timer(w.timer)
		w.returned(w.pause_owner.pause())
		w.returned(w.pause_owner.resume())
		w.expect({
			"settle child -> true",
			"=> true",
			"=> true",
		})
	end)
end

local function drops_the_refresh_a_stuck()
	with_control({}, function(w)
		w.create()
		w.skip()
		w.returned(w.fire(w.timer, true))
		w.returned(w.pause_owner.pause())
		w.idle()
		w.expect({
			"-- timer fires",
			"timer observed",
			"=> false",
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama initial installed-model refresh terminal'",
			"settle child -> false",
			"=> true",
			"idle: true",
		})
	end)
end

local function drops_the_requested_refresh_when_the_stop()
	with_control({ modes = { ["timer.onSettled"] = false,
		["timer.cancel"] = function(handle) handle.timer = nil; return true end } }, function(w)
		w.create()
		w.skip()
		w.returned(w.fire(w.timer, true))
		w.returned(w.pause_owner.pause())
		w.idle()
		w.expect({
			"-- timer fires",
			"timer observed",
			"=> false",
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama initial installed-model refresh terminal'",
			"settle child -> false",
			"=> true",
			"idle: true",
		})
	end)
end

--- Pauses over a timer whose native part vanished without telling its observers.
local function pause_vanished(delivered, expected)
	with_control({ modes = { ["timer.onSettled"] = false } }, function(w)
		w.create()
		w.skip()
		if delivered then w.returned(w.fire(w.timer, true)) end
		w.timer.timer = nil
		w.returned(w.pause_owner.pause())
		w.idle()
		w.expect(expected)
	end)
end

local function releases_a_paused_timer_whose()
	pause_vanished(false, {
		"settle child -> true",
		"settle child -> false",
		"=> true",
		"idle: true",
	})
	pause_vanished(true, {
		"-- timer fires",
		"timer observed",
		"=> false",
		"settle child -> true",
		"finish 'Ollama initial installed-model refresh terminal'",
		"settle child -> false",
		"=> true",
		"idle: true",
	})
end

local function abandons_a_timer_when_the_script()
	with_control({}, function(w)
		w.modes["timer.after"] = function(handle)
			w.returned(w.pause_owner.pause())
			w.state(TIMER)
			return handle, true
		end
		w.create()
		w.idle()
		w.expect({
			"registry {backend=Ollama, require_owned=true}",
			"create owner 'Ollama model maintenance'",
			"register pause owner 'ollama_model_maintenance'",
			"adopt 'Ollama initial installed-model refresh'",
			"timer after 0 s",
			"=> false",
			"state of 'Ollama initial installed-model refresh': {acquiring=true, authorized=false, cancel_requested=true, delivery_during_acquisition=false, delivery_requested=false, delivery_seen=false, settled=false, start_committed=false}",
			"timer cancel",
			"settle child -> true",
			"finish 'Ollama initial refresh timer refusal'",
			"idle: true",
		})
	end)
end

local function stops_a_running_list_and_pauses()
	with_control({ enabled = false }, function(w)
		w.create()
		w.deps.state.llm_enabled = true
		w.manager.get_installed_models()
		w.skip()
		w.returned(w.pause_owner.pause())
		w.state(LIST)
		w.returned(w.pause_owner.pause())
		w.returned(w.pause_owner.resume())
		w.idle()
		w.expect({
			"terminate 'Ollama installed-model refresh'",
			"=> false",
			"state of 'Ollama installed-model refresh': {authorized=false, dispatching=false, requirement_registered=true, settled=false, start_committed=true, termination_accepted=true}",
			"=> false",
			"=> false",
			"idle: false",
		})
		w.returned(w.tasks[LIST].done(0, "a:1\n"))
		w.returned(w.manager.installed_model_names())
		w.returned(w.pause_owner.pause())
		w.returned(w.pause_owner.resume())
		w.expect({
			"settle child -> true",
			"finish 'Ollama installed-model refresh terminal'",
			"=> false",
			"=> nil",
			"=> true",
			"=> true",
		})
	end)
end

local function names_a_refused_stop_of_the_paused()
	with_control({ enabled = false, modes = { [LIST .. ".terminate"] = false } }, function(w)
		w.create()
		w.deps.state.llm_enabled = true
		w.manager.get_installed_models()
		w.skip()
		w.returned(w.pause_owner.pause())
		w.modes[LIST .. ".terminate"] = function(task) task.done(15, ""); return false end
		w.returned(w.pause_owner.pause())
		w.expect({
			"terminate 'Ollama installed-model refresh'",
			"error: Ollama installed-model refresh pause termination refused; exact handle retained: false.",
			"=> false",
			"terminate 'Ollama installed-model refresh'",
			"settle child -> true",
			"finish 'Ollama installed-model refresh terminal'",
			"settle child -> false",
			"=> true",
		})
	end)
end

local function starts_no_maintenance_while_the_script()
	local yes, raise = function() return true end, function() error("scripted failure") end
	local unknown = function() return nil end
	for _, control in ipairs({
		{ is_paused = yes }, { is_paused = raise }, { is_paused = unknown }, { is_paused = World.ABSENT },
		{ is_pause_transition_pending = yes }, { is_pause_transition_pending = raise },
		{ is_pause_transition_pending = unknown }, { is_pause_transition_pending = World.ABSENT },
	}) do
		with_control({ control = control }, function(w)
			w.create()
			w.returned(w.manager.get_installed_models())
			w.expect({
				"registry {backend=Ollama, require_owned=true}",
				"create owner 'Ollama model maintenance'",
				"register pause owner 'ollama_model_maintenance'",
				"debug: Ollama initial installed-model refresh rejected by model-maintenance pause admission.",
				"debug: Ollama installed-model refresh rejected by model-maintenance pause admission.",
				"=> {}",
			})
		end)
	end
end

local function starts_no_maintenance_when_its_pause()
	with_control({ control = { register_pause_owner = function() return false end } }, function(w)
		w.create()
		w.returned(w.manager.get_installed_models())
		w.expect({
			"registry {backend=Ollama, require_owned=true}",
			"create owner 'Ollama model maintenance'",
			"error: Ollama model-maintenance pause-owner registration refused: false.",
			"debug: Ollama initial installed-model refresh rejected by model-maintenance pause admission.",
			"debug: Ollama installed-model refresh rejected by model-maintenance pause admission.",
			"=> {}",
		})
	end)
	with_control({ control = { register_pause_owner = function() error("scripted failure") end } }, function(w)
		w.create()
		w.returned(w.manager.get_installed_models())
		w.expect({
			"registry {backend=Ollama, require_owned=true}",
			"create owner 'Ollama model maintenance'",
			"error: Ollama model-maintenance pause-owner registration refused: scripted failure [traceback].",
			"debug: Ollama initial installed-model refresh rejected by model-maintenance pause admission.",
			"debug: Ollama installed-model refresh rejected by model-maintenance pause admission.",
			"=> {}",
		})
	end)
end

local function needs_no_pause_owner_from_a_script()
	with_control({ control = { register_pause_owner = World.ABSENT, is_paused = World.ABSENT } }, function(w)
		w.create()
		w.expect({
			"registry {backend=Ollama, require_owned=true}",
			"create owner 'Ollama model maintenance'",
			"adopt 'Ollama initial installed-model refresh'",
			"timer after 0 s",
		})
	end)
end

local function reports_a_maintenance_operation_the_registry()
	with_ai_on({ [LIST .. ".terminate"] = false }, function(w)
		w.create()
		w.fire(w.timer)
		w.operation.finish(nil, "test revocation")
		w.skip()
		w.returned(w.manager.delete_model("a:1", w.callback("on_done")))
		w.expect({
			"terminate 'Ollama installed-model refresh'",
			"error: Ollama installed-model refresh pause termination refused; exact handle retained: false.",
			"error: Ollama model deletion ownership acquisition refused: prior_operation_unsettled.",
			"on_done(false)",
			"=> false",
		})
	end)
end

local function lists_nothing_when_the_script_paused_before_the_timer()
	with_control({}, function(w)
		w.create()
		w.skip()
		w.control.is_paused = function() return true end
		w.returned(w.fire(w.timer))
		w.expect({
			"-- timer fires",
			"settle child -> true",
			"finish 'Ollama initial installed-model refresh terminal'",
			"debug: Ollama installed-model refresh rejected by model-maintenance pause admission.",
			"=> false",
		})
	end)
end

helpers.describe("Ollama manager: model maintenance pause owner", function()
	helpers.it("settles a pending timer, stays closed while paused and reopens on resume", settles_a_pending_timer_stays)
	helpers.it("refuses to resume before a pause, and after a second resume", refuses_to_resume_before_a_pause)
	helpers.it("pauses only once a refused timer stop has settled", pauses_only_once_a_refused)
	helpers.it("drops the refresh a stuck timer requested when the script pauses", drops_the_refresh_a_stuck)
	helpers.it("drops the requested refresh when the stop settles without its observers", drops_the_requested_refresh_when_the_stop)
	helpers.it("releases a paused timer whose native part is already gone", releases_a_paused_timer_whose)
	helpers.it("abandons a timer when the script pauses while it is being armed", abandons_a_timer_when_the_script)
	helpers.it("stops a running list and pauses once its task has ended", stops_a_running_list_and_pauses)
	helpers.it("names a refused stop of the paused list", names_a_refused_stop_of_the_paused)
	helpers.it("starts no maintenance while the script is, becomes or may be paused", starts_no_maintenance_while_the_script)
	helpers.it("starts no maintenance when its pause owner was not registered", starts_no_maintenance_when_its_pause)
	helpers.it("needs no pause owner from a script control that registers none", needs_no_pause_owner_from_a_script)
	helpers.it("reports a maintenance operation the registry refuses", reports_a_maintenance_operation_the_registry)
	helpers.it("lists nothing when the script paused before the timer fired", lists_nothing_when_the_script_paused_before_the_timer)
end)
