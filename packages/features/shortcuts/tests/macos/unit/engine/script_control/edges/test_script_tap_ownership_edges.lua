--- tests/unit/shortcuts/engine/script_control/edges/test_script_tap_ownership_edges.lua

--- ==============================================================================
--- MODULE: Script Control Tap Ownership Edges
--- DESCRIPTION:
--- The script tap answers only while it and its watchdog are fully owned: keys
--- that arrive while it starts, stops or half failed are left to the system, and
--- a half owned tap is never reported as started.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.shortcuts.engine.script_control.script_control_desk")

local SLOT = "script_altgr_enter"

--- The sentinel keyDown of the slot, delivered to a tap callback.
local function press(callback)
	return callback(Desk.key(Desk.SENTINEL[SLOT], { ctrl = true, shift = true }))
end

--- A terminal guard on the action the slot holds now.
local function guard_of(desk)
	return desk.sc.capture_action_delivery_guard(desk.sc.BINDING_PREFIX .. SLOT,
		desk.sc.get_shortcut_actions()[SLOT])
end

--- Lets a scenario edit each tap as the module creates it.
local function on_new_tap(edit)
	local gate = package.loaded["keyboard.adapters.event_tap_gate"]
	local create = gate.new
	gate.new = function(types, callback)
		return edit(create(types, callback), callback)
	end
	return function() gate.new = create end
end

--- Runs inside the watchdog's arming, before the scheduler answers.
local function while_arming(action)
	local scheduler = package.loaded["core.events.timer_scheduler"]
	local every = scheduler.every
	scheduler.every = function(seconds, callback)
		scheduler.every = every
		action(callback)
		return every(seconds, callback)
	end
end

--- A start whose watchdog is refused while a pause transaction forbids the stop,
--- which leaves the tap and the watchdog half owned.
local function half_started(desk)
	desk.defer_idle = true
	desk.sc.pause_all()
	desk.fail["timer.every"] = "false"
	helpers.assert_eq(desk.start(), false)
	desk.fail["timer.every"] = nil
end

helpers.describe("script control: a half owned tap", function()
	helpers.it("is neither reported started nor mistaken for a duplicate start", function()
		Desk.run(function(desk)
			half_started(desk)
			helpers.assert_nil(desk.sc.is_started())
			desk.forget_logs()
			helpers.assert_eq(desk.start(), false)
			helpers.assert_true(desk.logged("error",
				"Script control cannot start while prior native cleanup is pending."))
			helpers.assert_eq(desk.logged("warn", "called more than once"), false)
		end)
	end)

	helpers.it("leaves every key and recovery to the system", function()
		Desk.run(function(desk)
			half_started(desk)
			helpers.assert_eq(press(desk.tap.fn), false)
			desk.tap.enabled = false
			desk.watchdogs[1].callback()
			helpers.assert_eq(desk.tap.starts, 1)
		end)
	end)

	helpers.it("is not started while its watchdog is still being armed", function()
		Desk.run(function(desk)
			local seen
			while_arming(function(callback)
				seen = { started = desk.sc.is_started() }
				desk.tap.enabled = false
				callback()
				seen.starts = desk.tap.starts
				desk.tap.enabled = true
			end)
			helpers.assert_eq(desk.start(), true)
			helpers.assert_nil(seen.started)
			helpers.assert_eq(seen.starts, 1, "an unarmed watchdog recovers nothing")
		end)
	end)
end)

helpers.describe("script control: keys around start and stop", function()
	helpers.it("passes a chord that arrives while the tap is still starting", function()
		Desk.run(function(desk)
			local consumed
			on_new_tap(function(tap, callback)
				local start = tap.start
				function tap.start()
					consumed = press(callback)
					return start()
				end
				return tap
			end)
			helpers.assert_eq(desk.start(), true)
			helpers.assert_eq(consumed, false)
			helpers.assert_eq(press(desk.tap.fn), true, "the started tap takes it")
		end)
	end)

	helpers.it("passes a chord, and recovers nothing, while a stop is releasing", function()
		Desk.run(function(desk)
			desk.start(true)
			desk.fail["input.release"] = "false"
			desk.fail["keymap.pause"] = "false"
			desk.sc.pause_all()
			helpers.assert_eq(desk.sc.is_paused(), false)
			helpers.assert_eq(press(desk.tap.fn), true, "the started tap takes it")
			local input = package.loaded["platform.input.synthetic_input"]
			local release, seen = input.release_admission_fence, nil
			input.release_admission_fence = function(token)
				seen = { consumed = press(desk.tap.fn) }
				desk.tap.enabled = false
				desk.watchdogs[1].callback()
				seen.starts = desk.tap.starts
				return release(token)
			end
			desk.sc.stop()
			helpers.assert_eq(seen.consumed, false)
			helpers.assert_eq(seen.starts, 1)
		end)
	end)
end)

helpers.describe("script control: delivery guards across restarts", function()
	helpers.it("does not accept an action sealed before the tap started", function()
		Desk.run(function(desk)
			local sealed = guard_of(desk)
			desk.start()
			helpers.assert_eq(sealed(), false)
			helpers.assert_eq(guard_of(desk)(), true, "one sealed now is accepted")
		end)
	end)

	helpers.it("does not accept an action sealed while a failed start was creating its tap", function()
		Desk.run(function(desk)
			local sealed
			local restore = on_new_tap(function()
				sealed = guard_of(desk)
				return nil
			end)
			helpers.assert_eq(desk.start(), false)
			restore()
			helpers.assert_eq(desk.start(), true)
			helpers.assert_eq(sealed(), false)
		end)
	end)
end)

helpers.describe("script control: unreadable native state", function()
	helpers.it("reads a tap that lost its state query as not started, and restarts it", function()
		Desk.run(function(desk)
			local logger = package.loaded["core.logger.engine.logger"]
			local raised = 0
			logger.pcall = function(_, fn, ...)
				local results = table.pack(pcall(fn, ...))
				if not results[1] then raised = raised + 1 end
				return table.unpack(results, 1, results.n)
			end
			desk.start()
			desk.tap.isEnabled = nil
			helpers.assert_nil(desk.sc.is_started())
			desk.watchdogs[1].callback()
			helpers.assert_true(desk.logged("warn", "was disabled by macOS"))
			helpers.assert_eq(raised, 0, "a missing query is never called")
		end)
	end)

	helpers.it("says why the watchdog could not be scheduled", function()
		Desk.run(function(desk)
			desk.fail["timer.every"] = "throw"
			helpers.assert_eq(desk.start(), false)
			helpers.assert_true(desk.logged("error", "eventtap startup rolled back — every exploded"))
		end)
	end)

	helpers.it("keeps a tap whose stop answers no, even when it reads disabled", function()
		Desk.run(function(desk)
			desk.start()
			function desk.tap.stop()
				desk.tap.enabled = false
				return false
			end
			helpers.assert_eq(desk.sc.stop(), false)
			helpers.assert_nil(desk.sc.is_started())
		end)
	end)

	helpers.it("keeps a tap that stays enabled, or whose state cannot be read", function()
		for _, enabled in ipairs({ true, "unreadable" }) do
			Desk.run(function(desk)
				desk.start()
				function desk.tap.stop() return desk.tap end
				if enabled == "unreadable" then desk.fail["tap.query"] = "throw" end
				helpers.assert_eq(desk.sc.stop(), false)
				helpers.assert_nil(desk.sc.is_started())
			end)
		end
	end)
end)

helpers.describe("script control: action labels", function()
	helpers.it("loads with no labels when the action list is absent", function()
		Desk.run(function(desk)
			helpers.assert_nil(next(desk.sc.ACTION_LABELS))
		end, function(desk) desk.sg_names = true end)
	end)
end)
