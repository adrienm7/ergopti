--- tests/support/keyboard/recovery_probe.lua

--- ==============================================================================
--- MODULE: Recovery Probe
--- DESCRIPTION:
--- Records, in one ordered list, the timers the remap engine arms and cancels and
--- the guardian questions it asks and gives up, and lets a test break any one.
---
--- FEATURES & RATIONALE:
--- 1. Wraps the scheduler and controller doubles of guardian_recovery_fixture, so
---    a fault is what the real port can do: raise, commit nothing, hand back a
---    timer that already fired, or run the callback before returning.
--- 2. Arm and ask faults are consumed in order; cancel and give-up faults stay
---    until the test removes them, which is what a retry has to survive.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")

local SCHEDULER = "core.events.timer_scheduler"
local LEASE = "keyboard.adapters.karabiner.lease_controller"

--- How a scheduler can fail to hand over a committed timer.
local ARM_FAULTS = {
	raise = function() error("synthetic-arm-failure") end,
	["nil"] = function() return nil, true end,
	text = function() return "timer", true end,
	uncommitted = function(arm, delay, callback)
		local timer = arm(delay, callback)
		return timer, false
	end,
	["unproven"] = function(arm, delay, callback)
		local timer = arm(delay, callback)
		return timer, nil
	end,
	fired = function(arm, delay, callback)
		local timer = arm(delay, callback)
		timer.fired = true
		return timer, true
	end,
	early = function(arm, delay, callback)
		local timer = arm(delay, callback)
		callback()
		return timer, true
	end,
}
M.ARM_FAULTS = { "raise", "nil", "text", "uncommitted", "unproven", "fired", "early" }
-- Those that hand back a native timer someone must stop.
M.ARM_FAULTS_WITH_TIMER = { uncommitted = true, unproven = true, fired = true, early = true }

--- Records and breaks the timers armed and canceled.
--- @param probe table The probe being built.
--- @param note function Appends one event.
local function wrap_scheduler(probe, note)
	local scheduler = package.loaded[SCHEDULER]
	local arm, cancel = scheduler.after, scheduler.cancel
	function scheduler.after(delay, callback)
		note("arm:" .. tostring(delay))
		local function original(...)
			local timer, committed = arm(...)
			probe.timers[#probe.timers + 1] = timer
			return timer, committed
		end
		local fault = table.remove(probe.arm_faults, 1)
		if fault and fault ~= "none" then return ARM_FAULTS[fault](original, delay, callback) end
		return original(delay, callback)
	end
	function scheduler.cancel(timer)
		-- The scheduler clears the native handle of a timer that fires by itself.
		if type(timer) == "table" and timer.firing then
			timer.firing = nil
			return cancel(timer)
		end
		local delay = type(timer) == "table" and tostring(timer.delay) or tostring(timer)
		note("cancel:" .. delay)
		local fault = probe.cancel_faults[delay]
		if fault == "raise" then error("synthetic-cancel-failure") end
		if fault == "false" then return false end
		return cancel(timer)
	end
end

--- Records and breaks the guardian questions.
--- @param probe table The probe being built.
--- @param note function Appends one event.
local function wrap_guardian(probe, note)
	local lease = package.loaded[LEASE]
	for field, kind in pairs({ probe_guardian_status = "probe", register_guardian = "register" }) do
		local ask = lease[field]
		lease[field] = function(on_done)
			note("ask:" .. kind)
			local fault = table.remove(probe.ask_faults, 1)
			if fault == "raise" then error("synthetic-ask-failure") end
			if fault == "nil" then return nil end
			if fault == "refused" then return nil, "synthetic-ask-refusal" end
			local handle, err = ask(on_done)
			if type(handle) == "table" then
				local give_up = handle.terminate
				handle.terminate = function()
					note("give-up")
					if probe.give_up_fault == "raise" then error("synthetic-give-up-failure") end
					if probe.give_up_fault == "false" then return false end
					return give_up()
				end
				if fault == "endless" then handle.terminate = nil end
			end
			probe.asked[#probe.asked + 1] = handle
			return handle, err
		end
	end
end

--- Gives a probe what a test asks of it.
--- @param probe table The probe being built.
--- @param note function Appends one event.
local function add_questions(probe, note)
	--- Returns what happened since the last call.
	function probe.take()
		local taken = probe.events
		probe.events = {}
		return taken
	end

	--- Compares everything since the last look with this list.
	function probe.expect(...)
		local expected, actual = table.concat({ ... }, " "), table.concat(probe.take(), " ")
		helpers.assert_true(actual == expected, "expected: " .. expected .. "\n      got: " .. actual)
	end

	--- Runs the callback of the newest timer, as its deadline would.
	--- @param delay number|nil Only the newest one of this delay.
	--- @param late boolean|nil True for a callback already queued when it was canceled.
	function probe.fire(delay, late)
		for index = #probe.timers, 1, -1 do
			local timer = probe.timers[index]
			if delay == nil or timer.delay == delay then
				timer.firing = true
				local fired = timer:fire(late)
				timer.firing = nil
				return fired
			end
		end
		error("no timer of " .. tostring(delay) .. " s was armed")
	end

	--- Replaces M.regenerate, whose attempts then wait for the test's answer.
	--- @param remap table The engine.
	--- @return table attempts Each { answer = fn(ok, reason), arguments }.
	function probe.hold_attempts(remap)
		local attempts = { returns = true }
		remap.regenerate = function(...)
			note("attempt")
			attempts[#attempts + 1] = { answer = (...), arguments = { ... }, count = select("#", ...) }
			if attempts.raises then error("synthetic-regeneration-failure") end
			return attempts.returns
		end
		return attempts
	end
end

--- Wraps the doubles of one fixture scope.
--- @return table probe
function M.attach()
	local probe = {
		events = {}, timers = {}, asked = {},
		arm_faults = {}, ask_faults = {}, cancel_faults = {}, give_up_fault = nil,
	}
	local function note(event) probe.events[#probe.events + 1] = event end

	wrap_scheduler(probe, note)
	wrap_guardian(probe, note)
	add_questions(probe, note)
	return probe
end

return M
