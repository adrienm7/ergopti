--- tests/unit/platform/input/adapters/test_keyboard_hook_lifecycle.lua

--- ==============================================================================
--- MODULE: Keyboard Hook Lifecycle
--- DESCRIPTION:
--- The hook says it runs only while macOS says so. A tap that does not start is
--- rolled back, one that does not stop stays owned and silent until it does, and
--- no second tap is made while the first may still be live.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.input_adapters_world")
local EventTap = require("tests.support.platform.input_adapters_eventtap")

--- Runs a case over a fresh adapter.
--- @param callback function Receives the hook, the fake eventtap and the logger.
local function with_hook(callback)
	local eventtap = EventTap.make()
	World.with_adapter("platform.input.keyboard_hook", { hs = {
		eventtap = eventtap,
		application = { frontmostApplication = function() return nil end },
		timer = { secondsSinceEpoch = function() return 0 end },
	} }, function(hook, logger) callback(hook, eventtap, logger) end)
end

--- A raw consumer that counts its events and consumes them.
local function counting()
	local seen = { count = 0 }
	return { onEvent = function() seen.count = seen.count + 1; return true end }, seen
end

helpers.describe("keyboard hook: a healthy tap", function()
	helpers.it("starts one tap of key downs, runs, then stops it", function()
		with_hook(function(hook, eventtap, logger)
			helpers.assert_eq(hook.isRunning(), false)
			local options, seen = counting()
			helpers.assert_eq(hook.start(options), true)
			local tap = eventtap.taps[1]
			helpers.assert_eq(tap.types, { EventTap.KEY_DOWN })
			helpers.assert_eq(hook.isRunning(), true)
			helpers.assert_eq(tap.handler({}), true)
			helpers.assert_eq(hook.stop(), true)
			helpers.assert_eq(tap.enabled, false)
			helpers.assert_eq(hook.isRunning(), false)
			helpers.assert_eq(tap.handler({}), false, "a stopped tap consumes nothing")
			helpers.assert_eq(seen.count, 1)
			helpers.assert_eq(hook.stop(), true, "a second stop has nothing to do")
			helpers.assert_eq(tap.calls.stop, 1)
			helpers.assert_eq(logger.count("error"), 0)
		end)
	end)

	helpers.it("listens to the caller's event types, or to key downs when they are no list", function()
		with_hook(function(hook, eventtap)
			hook.start({ eventTypes = { 11, 12 } })
			hook.start({ eventTypes = 11 })
			helpers.assert_eq(eventtap.taps[1].types, { 11, 12 })
			helpers.assert_eq(eventtap.taps[2].types, { EventTap.KEY_DOWN })
		end)
	end)

	helpers.it("replaces a running tap: the first one is stopped and inert", function()
		with_hook(function(hook, eventtap, logger)
			local first, first_seen = counting()
			local second, second_seen = counting()
			hook.start(first)
			helpers.assert_eq(hook.start(second), true)
			helpers.assert_eq(#eventtap.taps, 2)
			helpers.assert_eq(eventtap.taps[1].enabled, false)
			helpers.assert_eq(eventtap.taps[1].handler({}), false)
			helpers.assert_eq(eventtap.taps[2].handler({}), true)
			helpers.assert_eq({ first_seen.count, second_seen.count }, { 0, 1 })
			helpers.assert_eq(logger.count("error"), 0)
		end)
	end)

	helpers.it("starts again with its last options when none are given", function()
		with_hook(function(hook, eventtap)
			local options, seen = counting()
			options.eventTypes = { 12 }
			hook.start(options)
			hook.stop()
			helpers.assert_eq(hook.start(), true)
			helpers.assert_eq(eventtap.taps[2].types, { 12 })
			helpers.assert_eq(eventtap.taps[2].handler({}), true)
			helpers.assert_eq(seen.count, 1)
		end)
	end)

	helpers.it("starts without any option", function()
		with_hook(function(hook, eventtap)
			helpers.assert_eq(hook.start(), true)
			helpers.assert_eq(eventtap.taps[1].types, { EventTap.KEY_DOWN })
		end)
	end)

	helpers.it("delivers nothing between the native start and its proof", function()
		with_hook(function(hook, eventtap)
			local options, seen = counting()
			eventtap.hooks.start = function(tap)
				tap.enabled = true
				helpers.assert_eq(tap.handler({}), false)
				return tap
			end
			helpers.assert_eq(hook.start(options), true)
			helpers.assert_eq(seen.count, 0)
		end)
	end)
end)

helpers.describe("keyboard hook: a tap that does not start", function()
	for name, refusal in pairs(EventTap.REFUSALS) do
		helpers.it("reports a constructor that " .. name, function()
			with_hook(function(hook, eventtap, logger)
				eventtap.hooks.new = refusal
				helpers.assert_eq(hook.start(counting()), false)
				helpers.assert_eq(hook.isRunning(), false)
				helpers.assert_eq(logger.count("error"), 1)
				eventtap.hooks.new = nil
				helpers.assert_eq(hook.start(), true, "a later start is free to try again")
			end)
		end)
	end

	helpers.it("rolls back a tap whose start raises", function()
		with_hook(function(hook, eventtap, logger)
			eventtap.hooks.start = function(tap) tap.enabled = true; error("start raised") end
			helpers.assert_eq(hook.start(counting()), false)
			local tap = eventtap.taps[1]
			helpers.assert_eq(tap.enabled, false)
			helpers.assert_eq(tap.handler({}), false)
			helpers.assert_eq(logger.count("error", "start raised"), 1)
			eventtap.hooks.start = nil
			helpers.assert_eq(hook.start(), true)
			helpers.assert_eq(tap.calls.stop, 1, "the released tap is not stopped again")
		end)
	end)

	for _, case in ipairs({
		{ "stays disabled", function() return false end },
		{ "gives no state", function() return nil end },
		{ "raises on its state", function() error("state raised") end },
	}) do
		helpers.it("rolls back a tap that " .. case[1], function()
			with_hook(function(hook, eventtap, logger)
				eventtap.hooks.isEnabled = case[2]
				helpers.assert_eq(hook.start(counting()), false)
				helpers.assert_eq(eventtap.taps[1].calls.stop, 1)
				helpers.assert_eq(eventtap.taps[1].handler({}), false)
				helpers.assert_true(logger.count("error") >= 1)
			end)
		end)
	end
end)

--- Starts a hook, makes its stop fail, and checks what is kept.
--- @param break_tap function Receives the eventtap and the tap; answers the repair.
local function check_retained(break_tap)
	with_hook(function(hook, eventtap, logger)
		local options, seen = counting()
		hook.start(options)
		local tap = eventtap.taps[1]
		local repair = break_tap(eventtap, tap)
		helpers.assert_eq(hook.stop(), false, "a stop that is not proven is refused")
		helpers.assert_true(logger.count("error") >= 1)
		helpers.assert_eq(tap.handler({}), false, "the kept tap is silent")
		helpers.assert_eq(hook.isRunning(), false)
		helpers.assert_eq(hook.start(options), false, "no second tap while the first may be live")
		helpers.assert_eq(#eventtap.taps, 1)
		repair()
		helpers.assert_eq(hook.stop(), true)
		helpers.assert_eq(tap.enabled, false)
		helpers.assert_eq(hook.start(options), true)
		helpers.assert_eq(#eventtap.taps, 2)
		helpers.assert_eq(seen.count, 0)
	end)
end

helpers.describe("keyboard hook: a tap that does not stop", function()
	helpers.it("keeps a tap whose stop raises", function()
		check_retained(function(eventtap)
			eventtap.hooks.stop = EventTap.REFUSALS.raises
			return function() eventtap.hooks.stop = nil end
		end)
	end)

	helpers.it("keeps a tap that stays enabled", function()
		check_retained(function(eventtap)
			eventtap.hooks.stop = function(tap) return tap end
			return function() eventtap.hooks.stop = nil end
		end)
	end)

	for name, refusal in pairs({ raises = EventTap.REFUSALS.raises, answers_nothing = EventTap.REFUSALS.answers_nothing }) do
		helpers.it("keeps a stopped tap whose state query " .. name, function()
			check_retained(function(eventtap)
				eventtap.hooks.isEnabled = refusal
				return function() eventtap.hooks.isEnabled = nil end
			end)
		end)
	end

	for _, method in ipairs({ "stop", "isEnabled" }) do
		helpers.it("keeps a tap that lost its " .. method .. " method", function()
			check_retained(function(_, tap)
				local native = tap[method]
				tap[method] = nil
				return function() tap[method] = native end
			end)
		end)
	end
end)

helpers.describe("keyboard hook: a tap macOS disabled", function()
	for _, case in ipairs({
		{ "is disabled", function(tap) return tap.enabled end },
		{ "gives no state", EventTap.REFUSALS.answers_nothing },
		{ "raises on its state", EventTap.REFUSALS.raises },
	}) do
		helpers.it("no longer runs once the tap " .. case[1] .. ", even when it comes back", function()
			with_hook(function(hook, eventtap)
				local options, seen = counting()
				hook.start(options)
				local tap = eventtap.taps[1]
				tap.enabled = false
				eventtap.hooks.isEnabled = case[2]
				helpers.assert_eq(hook.isRunning(), false)
				tap.enabled = true
				eventtap.hooks.isEnabled = nil
				helpers.assert_eq(hook.isRunning(), false)
				helpers.assert_eq(tap.handler({}), false)
				helpers.assert_eq(seen.count, 0)
				helpers.assert_eq(hook.start(), true)
				helpers.assert_eq(tap.enabled, false, "the old tap is stopped before its successor")
			end)
		end)
	end
end)
