--- tests/unit/shortcuts/adapters/test_physical_shortcut_hook_hostile_ports.lua

--- ==============================================================================
--- MODULE: Physical shortcut hook, hostile native ports (macOS)
--- DESCRIPTION:
--- A tap that cannot prove its state, a native call that stops the owner from
--- inside itself and an event without a key code never make the hook claim an
--- input it does not own, keep a debt it no longer has, or raise.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.adapters.physical_shortcut_hook_world")

--- Replaces the tap's state probe once the tap has been started.
local function probe_after_start(w, probe)
	w.hooks.start = function() w.tap.isEnabled = probe end
end

helpers.describe("physical shortcut hook: a tap state that proves nothing", function()
	helpers.it("(hook-hostile) refuses a probe that is not a function", function()
		World.run(function(w)
			probe_after_start(w, setmetatable({}, { __call = function() return true end }))
			local started, reason = w.start()
			helpers.assert_eq(started, false)
			helpers.assert_eq(reason, "tap_start_failed")
		end)
	end)

	helpers.it("(hook-hostile) refuses a probe that raises a boolean", function()
		World.run(function(w)
			probe_after_start(w, function() error(true, 0) end)
			local started, reason = w.start()
			helpers.assert_eq(started, false)
			helpers.assert_eq(reason, "tap_start_failed")
			helpers.assert_eq(w.owner.is_started(), false)
		end)
	end)
end)

helpers.describe("physical shortcut hook: a key event without a key code", function()
	helpers.it("(hook-hostile) passes it through without raising", function()
		World.run(function(w)
			w.start()
			local swallowed = w.press({}, { getKeyCode = function() return nil end })
			helpers.assert_eq(swallowed, false)
			helpers.assert_eq(#w.timers, 0)
		end)
	end)
end)

helpers.describe("physical shortcut hook: a port that stops the owner from inside", function()
	helpers.it("(hook-hostile) keeps no debt for a timer refused after a stop", function()
		World.run(function(w)
			w.start()
			package.loaded["core.events.timer_scheduler"].after = function()
				w.owner.stop()
				return nil
			end
			helpers.assert_eq(w.press(), false)
			helpers.assert_eq(w.owner.has_debt(), false)
		end)
	end)

	helpers.it("(hook-hostile) does not acknowledge a stop whose timer refused to cancel", function()
		World.run(function(w)
			w.start()
			w.press()
			local timer, stop = w.timers[1], w.tap.stop
			w.settings.cancel = true
			w.tap.stop = function(self)
				timer.settled()
				return stop(self)
			end
			helpers.assert_eq(w.owner.stop(), false)
			helpers.assert_eq(w.owner.has_debt(), false, "the premise: the timer settled during the stop")
		end)
	end)

	helpers.it("(hook-hostile) does not acknowledge a stop whose tap refused to stop", function()
		World.run(function(w)
			w.start()
			local stop, refused, nested = w.tap.stop, false, false
			w.tap.stop = function(self)
				if refused then return stop(self) end
				refused = true
				return {}
			end
			package.loaded["layouts.adapters.input_source_broker"].unsubscribe = function()
				if not nested then
					nested = true
					w.owner.stop()
				end
				return true
			end
			helpers.assert_eq(w.owner.stop(), false)
			helpers.assert_eq(w.owner.has_debt(), false, "the premise: the nested stop retired everything")
		end)
	end)

	helpers.it("(hook-hostile) does not acknowledge a stop whose unsubscribe was refused", function()
		World.run(function(w)
			w.start()
			local nested = false
			package.loaded["layouts.adapters.input_source_broker"].unsubscribe = function()
				if nested then return true end
				nested = true
				w.owner.stop()
				return false
			end
			helpers.assert_eq(w.owner.stop(), false)
			helpers.assert_eq(w.owner.has_debt(), false, "the premise: the nested stop retired everything")
		end)
	end)

	helpers.it("(hook-hostile) refuses a start stopped and re-sourced while subscribing", function()
		World.run(function(w)
			w.hooks.subscribe = function()
				w.owner.stop()
				w.source_changed()
			end
			local started, reason = w.start()
			helpers.assert_eq(started, false)
			helpers.assert_eq(reason, "source_subscription_failed")
			helpers.assert_eq(w.owner.is_started(), false)
		end)
	end)
end)
