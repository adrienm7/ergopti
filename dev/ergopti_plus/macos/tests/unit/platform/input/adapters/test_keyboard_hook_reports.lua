--- tests/unit/platform/input/adapters/test_keyboard_hook_reports.lua

--- ==============================================================================
--- MODULE: Keyboard Hook Reports
--- DESCRIPTION:
--- A refused tap is reported with the step that met it and what went wrong, so
--- one log line tells a lost start from a lost stop. A tap started again from
--- inside a native step is the one that stays.
--- ==============================================================================

local helpers = require("tests.helpers")
local EventTap = require("tests.support.platform.input_adapters_eventtap")

local with_hook = EventTap.with_keyboard_hook

local BROKEN_STATES = {
	{ "is unavailable", function(_, tap) tap.isEnabled = nil end },
	{ "failed — ", function(eventtap) eventtap.hooks.isEnabled = EventTap.REFUSALS.raises end },
	{ "returned odd", function(eventtap) eventtap.hooks.isEnabled = function() return "odd" end end },
}

helpers.describe("keyboard hook: a state that cannot be proven", function()
	for _, case in ipairs(BROKEN_STATES) do
		helpers.it("names the running check, the stop and the restart when the query " .. case[1], function()
			with_hook(function(hook, eventtap, logger)
				hook.start({})
				case[2](eventtap, eventtap.taps[1])
				hook.isRunning()
				hook.stop()
				hook.start({})
				for _, step in ipairs({ "isRunning()", "stop()", "start() preflight" }) do
					helpers.assert_eq(logger.count("error", step .. ": eventtap state query " .. case[1]), 1, step)
				end
			end)
		end)

		helpers.it("names the start and its rollback when the query " .. case[1], function()
			with_hook(function(hook, eventtap, logger)
				eventtap.hooks.start = function(tap)
					tap.enabled = true
					case[2](eventtap, tap)
					return tap
				end
				helpers.assert_eq(hook.start({}), false)
				for _, step in ipairs({ "start() commit", "start() rollback" }) do
					helpers.assert_eq(logger.count("error", step .. ": eventtap state query " .. case[1]), 1, step)
				end
			end)
		end)
	end

	helpers.it("names the rollback of a start that raised", function()
		with_hook(function(hook, eventtap, logger)
			eventtap.hooks.start = EventTap.REFUSALS.raises
			eventtap.hooks.stop = EventTap.REFUSALS.raises
			helpers.assert_eq(hook.start({}), false)
			helpers.assert_eq(logger.count("error", "start() rollback: eventtap stop failed"), 1)
		end)
	end)

	helpers.it("names a stop method that is gone and the replacement it forbids", function()
		with_hook(function(hook, eventtap, logger)
			hook.start({})
			eventtap.taps[1].stop = nil
			helpers.assert_eq(hook.start({}), false)
			helpers.assert_eq(logger.count("error", "start() preflight: eventtap stop is unavailable"), 1)
			helpers.assert_eq(logger.count("error", "replacement refused"), 1)
		end)
	end)

	helpers.it("notes a replaced tap, and no first one", function()
		with_hook(function(hook, _, logger)
			hook.start({})
			helpers.assert_eq(logger.count("debug", "previous tap stopped"), 0)
			hook.start({})
			helpers.assert_eq(logger.count("debug", "previous tap stopped"), 1)
		end)
	end)
end)

helpers.describe("keyboard hook: a start at an unusual moment", function()
	helpers.it("delivers nothing before the proof of a start that follows an idle stop", function()
		with_hook(function(hook, eventtap)
			local count = 0
			helpers.assert_eq(hook.stop(), true)
			eventtap.hooks.start = function(tap)
				tap.enabled = true
				helpers.assert_eq(tap.handler({}), false)
				return tap
			end
			helpers.assert_eq(hook.start({ onEvent = function() count = count + 1; return true end }), true)
			helpers.assert_eq(count, 0)
		end)
	end)

	helpers.it("keeps the tap started while the former one stopped", function()
		with_hook(function(hook, eventtap)
			hook.start({})
			eventtap.hooks.stop = function(tap)
				eventtap.hooks.stop, tap.enabled = nil, false
				helpers.assert_eq(hook.start({}), true)
				return tap
			end
			hook.stop()
			helpers.assert_eq(hook.isRunning(), true, "the successor is not forgotten")
			helpers.assert_eq(eventtap.taps[2].enabled, true)
		end)
	end)

	helpers.it("forgets the raw consumer of an earlier start", function()
		with_hook(function(hook, eventtap)
			local raw, chars = 0, 0
			hook.start({ onEvent = function() raw = raw + 1; return true end })
			hook.start({ onChar = function() chars = chars + 1 end })
			local event = { getCharacters = function() return "a" end }
			helpers.assert_eq(eventtap.taps[2].handler(event), false)
			helpers.assert_eq({ raw, chars }, { 0, 1 })
		end)
	end)
end)
