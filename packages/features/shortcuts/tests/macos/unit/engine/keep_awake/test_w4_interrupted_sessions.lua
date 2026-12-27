--- tests/unit/shortcuts/engine/keep_awake/test_w4_interrupted_sessions.lua

--- ==============================================================================
--- MODULE: Keep-awake sessions interrupted while starting (macOS)
--- DESCRIPTION:
--- A clock that fails, input or a stop that arrives in the middle of an
--- activation, and a late timer of a refused activation: none of them may leave
--- a banner, a credit, a grace period or a second jitter chain behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.keep_awake.system_desk")

local SCHEDULER = "core.events.timer_scheduler"
local GESTURES = "gestures.engine"
local SUBJECT = "shortcuts.engine.actions.system"

local function toggle(desk)
	return desk.system.toggle_awake()
end

local function scroll(desk, tap)
	desk.taps[tap].callback(desk:event({ type = desk.types.scrollWheel }))
end

local ENDINGS = {
	{ name = "the toggle", finish = toggle },
	{ name = "a driver stop", finish = function(desk) desk.system.stop_awake() end },
	{ name = "the user's activity", finish = function(desk)
		desk.awake = desk.awake + 60
		scroll(desk, 1)
		desk:run_deferred()
	end },
}

helpers.describe("keep-awake grace of an ended session", function()
	for _, case in ipairs(ENDINGS) do
		helpers.it("does not cover the next one after " .. case.name .. ", whatever the clock reads", function()
			Desk.with({}, function(desk)
				toggle(desk)
				local first_start = desk.awake
				case.finish(desk)
				desk.awake = first_start + 0.2
				local scheduler = package.loaded[SCHEDULER]
				local read, pending = scheduler.awake_time, true
				scheduler.awake_time = function()
					if pending then
						pending = false
						scroll(desk, 2)
					end
					return read()
				end
				toggle(desk)
				desk:run_deferred()
				helpers.assert_eq(desk.system.is_awake_active(), false)
			end)
		end)
	end
end)

helpers.describe("keep-awake session whose start could not be stamped", function()
	helpers.it("is stopped without credit, not even the previous session's start", function()
		Desk.with({}, function(desk)
			toggle(desk)
			desk.epoch = desk.epoch + 5
			toggle(desk)
			helpers.assert_eq(#desk.passive, 1)
			local clock = _G.hs.timer.secondsSinceEpoch
			_G.hs.timer.secondsSinceEpoch = function() error("no clock", 0) end
			helpers.assert_eq(pcall(toggle, desk), false)
			_G.hs.timer.secondsSinceEpoch = clock
			desk.epoch = desk.epoch + 60
			helpers.assert_eq(desk.system.stop_awake(), true)
			helpers.assert_eq(#desk.passive, 1)
		end)
	end)
end)

helpers.describe("keep-awake interrupted activations", function()
	helpers.it("closes, at the next start, a banner a stop inside the activation left up", function()
		Desk.with({ alert_id = "first" }, function(desk)
			local front = _G.hs.application.frontmostApplication
			_G.hs.application.frontmostApplication = function()
				_G.hs.application.frontmostApplication = front
				desk.system.stop_awake()
				return front()
			end
			toggle(desk)
			helpers.assert_eq(desk.closed, {})
			desk.alert_id = "second"
			toggle(desk)
			helpers.assert_eq(desk.closed, { { id = "first", fade = 0 } })
		end)
	end)

	helpers.it("ignores the late tick of a refused start once the driver stopped keep-awake", function()
		Desk.with({ timer_plans = { [1] = { committed = false } } }, function(desk)
			helpers.assert_eq(toggle(desk), false)
			desk.system.stop_awake()
			helpers.assert_eq(toggle(desk), true)
			local moves, timers = #desk.moves, #desk.timers
			desk:fire(1)
			helpers.assert_eq(#desk.moves, moves)
			helpers.assert_eq(#desk.timers, timers)
		end)
	end)
end)

helpers.describe("wrap selection around other actions", function()
	local function press(desk)
		return desk.taps[1].callback(desk:event({ chars = "(" }))
	end

	helpers.it("reuses the selection it read for a key that did not wrap", function()
		Desk.with({ selection = "word" }, function(desk)
			local seen = {}
			desk.system.wrap_event_decision = function(_, _, _, has_selection)
				seen[#seen + 1] = has_selection
				return "passthrough"
			end
			desk.system.bind_wrap_text_if_selected()
			press(desk)
			press(desk)
			helpers.assert_eq(seen, { true, true })
			helpers.assert_eq(desk.selection_reads, 1)
		end)
	end)

	helpers.it("treats the selection as consumed even if a tap key ran during the wrap", function()
		Desk.with({ selection = "word" }, function(desk)
			desk.system.bind_wrap_text_if_selected()
			desk.system.bind_tap_keys(nil, function() return function() end end)
			desk.on_wrap = function() desk.taps[2].callback(desk:event({ keycode = 18 })) end
			press(desk)
			press(desk)
			helpers.assert_eq(desk.selection_reads, 1)
			helpers.assert_eq(#desk.wraps, 1)
		end)
	end)
end)

helpers.describe("system actions without a gesture engine", function()
	helpers.it("still runs a wheel binding when the engine failed to load with a bare value", function()
		Desk.with({ gestures = false }, function(desk)
			package.preload[GESTURES] = function() error(true, 0) end
			package.loaded[SUBJECT] = nil
			local system = require(SUBJECT)
			system.bind_layer_wheel(nil, function()
				return { code = "wheel", strokes = { { mods = {}, keycode = 1 } } }
			end)
			desk.listeners["shortcuts.layer_wheel"]("entered")
			desk.taps[1].callback(desk:event({ properties = { axis1 = 1 } }))
			helpers.assert_eq(desk:run_deferred(), { true })
			helpers.assert_eq(#desk.strokes, 1)
		end)
	end)
end)
