--- tests/support/keyboard/lease_inputs_probe.lua

--- ==============================================================================
--- MODULE: Lease Inputs Probe
--- DESCRIPTION:
--- Records, in one ordered list, what the remap engine asks of the resources a
--- lease owns: gesture watcher, four window hotkeys, app tracker, classifier and
--- exact fence. Any of them can be told to refuse or to raise.
---
--- FEATURES & RATIONALE:
--- 1. Wraps the doubles of guardian_recovery_fixture inside its scope, so every
---    call the engine makes still reaches the double and its bookkeeping.
--- 2. A fault stays until the test removes it: a second refusal and a later
---    success are both reachable.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local fixture = require("tests.support.guardian_recovery_fixture")

local WATCHERS = "keyboard.engine.runtime.watchers"
local LEASE = "keyboard.adapters.karabiner.lease_controller"
local CLASSIFIER = "metrics.adapters.kc_bridge"
local REGISTRAR = "platform.input.hotkey_registrar"
local GENERATOR = "keyboard.engine.runtime.generator"

local STARTS = {
	["gesture.start"] = "start_gesture_watcher",
	["bind:cycle"] = "start_cycle_windows_hotkey",
	["bind:windows"] = "start_alt_tab_windows_hotkey",
	["bind:monitor"] = "start_alt_tab_monitor_hotkey",
	["bind:apps"] = "start_alt_tab_apps_hotkey",
}

-- What a complete mount and a complete release look like, in their order.
M.MOUNT = { "gesture.start", "bind:cycle", "bind:windows", "bind:monitor", "bind:apps" }
M.RELEASE = {
	"gesture.stop:gesture", "unbind:cycle", "unbind:windows", "unbind:apps", "unbind:monitor", "tracker.stop",
}
-- The same release once nothing is held any more.
M.EMPTY_RELEASE = { "gesture.stop:none", "tracker.stop" }
-- What a settled phase without live rules does once nothing is held.
M.ENDED = { "classifier.clear", "gesture.stop:none", "tracker.stop" }

--- Joins lists into one, for an expected order made of the lists above.
--- @param ... table|string Lists of events, or one event.
--- @return table events
function M.join(...)
	local events = {}
	for _, part in ipairs({ ... }) do
		if type(part) == "string" then part = { part } end
		for _, event in ipairs(part) do events[#events + 1] = event end
	end
	return events
end

--- Gives a probe what a test asks of it.
--- @param probe table The probe being built.
--- @param calls table The fixture's record.
local function add_questions(probe, calls)
	--- Replaces the answer of the nth status question from now on, once.
	--- @param nth integer 1 for the next question.
	--- @param answer function Called with the double; what it returns is the answer.
	function probe.on_status(nth, answer)
		local double = package.loaded[LEASE]
		local original, asked = double.status, 0
		double.status = function(...)
			asked = asked + 1
			if asked ~= nth then return original(...) end
			double.status = original
			return answer(original)
		end
	end

	--- Returns what happened since the last call, the builds left out.
	function probe.take()
		local taken = {}
		for _, event in ipairs(probe.events) do
			if event ~= "build" then taken[#taken + 1] = event end
		end
		probe.events = {}
		return taken
	end

	--- Compares everything since the last look with the lists joined in order.
	function probe.expect(...)
		local expected, actual = table.concat(M.join(...), " "), table.concat(probe.take(), " ")
		helpers.assert_true(actual == expected, "expected: " .. expected .. "\n      got: " .. actual)
	end

	--- Asks a public regeneration and returns the list its answers land in.
	function probe.regenerate(remap)
		local answers = {}
		answers.accepted = remap.regenerate(function(ok, reason)
			answers[#answers + 1] = { ok = ok, reason = reason }
		end)
		return answers
	end

	--- Brings a fixture that started idle to a live generation with its inputs.
	function probe.go_live(remap)
		local answers = probe.regenerate(remap)
		calls.deliver_ready()
		calls.deliver_resumed()
		helpers.assert_eq(calls.phase, "active")
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].ok, true, tostring(answers[1].reason))
		probe.take()
	end
end

--- Wraps the doubles of one fixture scope.
--- @param calls table The fixture's record.
--- @return table probe
function M.attach(calls)
	local probe = { events = {}, faults = {}, fences = {}, state = nil, watched = nil, classified = nil }

	local function wrap(module_name, field, name_of)
		local double = package.loaded[module_name]
		local original = double[field]
		double[field] = function(...)
			local name = name_of(...)
			probe.events[#probe.events + 1] = name
			local fault = probe.faults[name]
			if type(fault) == "function" then return fault(original, ...) end
			if fault == "raise" then error("synthetic-" .. name) end
			if fault == "false" then return false end
			if fault == "nil" then return nil end
			return original(...)
		end
	end
	local function kind_of(handle) return type(handle) == "table" and tostring(handle.kind) or "none" end

	for name, field in pairs(STARTS) do
		wrap(WATCHERS, field, function(...)
			if name == "gesture.start" then probe.watched = { engine = (...), token = select(2, ...) } end
			return name
		end)
	end
	wrap(WATCHERS, "stop_gesture_watcher", function(handle) return "gesture.stop:" .. kind_of(handle) end)
	wrap(WATCHERS, "stop_alt_tab_apps_tracker", function() return "tracker.stop" end)
	wrap(REGISTRAR, "unbind", function(handle) return "unbind:" .. kind_of(handle) end)
	wrap(CLASSIFIER, "refresh_managed_set", function(bindings, actions)
		probe.classified = { bindings = bindings, actions = actions }
		return "classifier.refresh"
	end)
	wrap(CLASSIFIER, "clear_managed_set", function() return "classifier.clear" end)
	wrap(LEASE, "resume_prepared", function() return "resume" end)
	wrap(LEASE, "resume", function() return "resume" end)
	wrap(LEASE, "stop_exact", function(token, reason, on_fenced)
		probe.fences[#probe.fences + 1] = { token = token, reason = reason, on_fenced = on_fenced }
		return "fence"
	end)
	wrap(GENERATOR, "build_karabiner_json", function(state)
		probe.state = state
		return "build"
	end)

	add_questions(probe, calls)
	return probe
end

local OPENINGS = {
	public = { initial_phase = "idle" },
	resume = { initial_phase = "paused", paused = true },
	enable = { initial_phase = "idle", enabled = false },
	["enable while paused"] = { initial_phase = "idle", enabled = false, paused = true },
}

--- Runs a body over an engine whose lease is started and not yet ready.
--- @param opening string Who asked for it: a key of OPENINGS.
--- @param body function Called with (calls, probe, answers, remap).
function M.with_started_lease(opening, body)
	fixture.with_remap(OPENINGS[opening], function(remap, calls)
		local probe = M.attach(calls)
		local answers = {}
		local function on_done(ok, reason) answers[#answers + 1] = { ok = ok, reason = reason } end
		if opening == "public" then
			remap.regenerate(on_done)
		elseif opening == "resume" then
			remap.resume(on_done)
		else
			remap.set_enabled(true, on_done)
		end
		helpers.assert_eq(#calls.start_callbacks, 1, "the lease must be started")
		probe.take()
		body(calls, probe, answers, remap)
	end)
end

return M
