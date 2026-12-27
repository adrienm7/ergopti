--- tests/unit/shortcuts/engine/keep_awake/test_w4_retired_handles.lua

--- ==============================================================================
--- MODULE: Handles keep-awake and the taps let go (macOS)
--- DESCRIPTION:
--- A timer that fired or was canceled, a refused timer answer and a stopped tap
--- are dropped at once: nothing hands them back to the machine later.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.keep_awake.system_desk")

local SCHEDULER = "core.events.timer_scheduler"

--- Records every cancellation asked for something that holds no native timer.
--- @return table stale The retired handles handed back to the scheduler.
local function watch_cancels()
	local scheduler, stale = package.loaded[SCHEDULER], {}
	local cancel = scheduler.cancel
	scheduler.cancel = function(handle)
		if type(handle) ~= "table" or not handle.timer then stale[#stale + 1] = handle end
		return cancel(handle)
	end
	return stale
end

local function toggle(desk)
	return desk.system.toggle_awake()
end

local SESSIONS = {
	{ name = "a session toggled twice with a cursor return pending", play = function(desk)
		toggle(desk)
		desk:fire(1)
		toggle(desk)
		toggle(desk)
		toggle(desk)
	end },
	{ name = "a jitter tick that fired", play = function(desk)
		toggle(desk)
		desk:fire(1)
		toggle(desk)
	end },
	{ name = "a cursor return that fired", play = function(desk)
		toggle(desk)
		desk:fire(1)
		desk:fire(2)
		toggle(desk)
	end },
	{ name = "a cursor return the scheduler could not build", options = { timer_plans = { [2] = { raise = true } } },
		play = function(desk)
			toggle(desk)
			desk:fire(1)
			toggle(desk)
		end },
}

helpers.describe("keep-awake timers", function()
	for _, case in ipairs(SESSIONS) do
		helpers.it("cancels no retired handle after " .. case.name, function()
			Desk.with(case.options, function(desk)
				local stale = watch_cancels()
				case.play(desk)
				helpers.assert_eq(#stale, 0)
				helpers.assert_eq(desk.system.is_awake_active(), false)
			end)
		end)
	end

	helpers.it("keeps nothing of a refused tick that is no timer handle", function()
		Desk.with({}, function(desk)
			local stale = watch_cancels()
			local scheduler = package.loaded[SCHEDULER]
			local after = scheduler.after
			scheduler.after = function() return "refused", false end
			helpers.assert_eq(toggle(desk), false)
			scheduler.after = after
			helpers.assert_eq(toggle(desk), true)
			helpers.assert_eq(#stale, 0)
		end)
	end)
end)

helpers.describe("system tap owners", function()
	helpers.it("lets the native tap go once its stop is proven", function()
		Desk.with({}, function(desk)
			local owner = desk.system.bind_tap_keys(nil, function() return nil end)
			helpers.assert_eq(owner.tap, desk.taps[1])
			helpers.assert_eq(owner:delete(), true)
			helpers.assert_eq(owner.tap, nil)
		end)
	end)

	helpers.it("watches no gesture type the system answers false for", function()
		Desk.with({ gesture_types = { swipe = false, rotate = 18 } }, function(desk)
			toggle(desk)
			local watched = {}
			for _, kind in ipairs(desk.taps[1].types) do watched[kind] = true end
			helpers.assert_eq(watched[18], true)
			helpers.assert_eq(watched[false], nil)
		end)
	end)
end)
