--- tests/unit/platform/input/synthetic_input/test_owed_restore.lua

--- ==============================================================================
--- MODULE: The Borrowed Clipboard Goes Back Once
--- DESCRIPTION:
--- When the restore a paste still owes runs: from its timer, before a key the
--- user copies or pastes with, before another borrow, and at once without a
--- timer. Never twice.
--- ==============================================================================

local h = require("tests.helpers")
local Codes = require("platform.input.evdev_codes")

local OWED, TIMER = "clipboard.adapters.owed_restore", "core.events.timer_scheduler"

--- Runs a case over a scripted timer.
--- @param armed boolean Whether a timer can be armed.
--- @param body function Receives (owed, timers).
local function with_owed(armed, body)
	local timers = {}
	local restore = h.keep_loaded({ TIMER })
	package.loaded[TIMER] = {
		after = function(seconds, callback)
			timers[#timers + 1] = { armed = armed, seconds = seconds, fire = callback }
			return timers[#timers]
		end,
		cancel = function(timer) timer.cancelled = true end,
	}
	local ok, err = pcall(function() body(h.fresh_module(OWED), timers) end)
	restore()
	if not ok then error(err, 0) end
end

--- A restore that counts its calls.
local function counted()
	local calls = { n = 0 }
	return calls, function() calls.n = calls.n + 1 end
end

h.describe("owed clipboard restore", function()
	h.it("runs from its timer, once", function()
		with_owed(true, function(owed, timers)
			local calls, restore = counted()
			owed.owe(restore, 250)
			h.assert_eq({ calls.n, #timers, timers[1].seconds }, { 0, 1, 0.25 })
			timers[1].fire()
			h.assert_eq(calls.n, 1)
			timers[1].fire()
			owed.settle()
			h.assert_eq({ calls.n, timers[1].cancelled }, { 1, nil })
		end)
	end)

	h.it("runs when it is settled, and its timer then does nothing", function()
		with_owed(true, function(owed, timers)
			owed.settle()
			local calls, restore = counted()
			owed.owe(restore, 1)
			owed.settle()
			h.assert_eq({ calls.n, timers[1].cancelled }, { 1, true })
			timers[1].fire()
			owed.settle()
			h.assert_eq(calls.n, 1)
		end)
	end)

	h.it("gives the first clipboard back before a second one is owed", function()
		with_owed(true, function(owed, timers)
			local first, restore_first = counted()
			local second, restore_second = counted()
			owed.owe(restore_first, 1)
			owed.owe(restore_second, 1)
			h.assert_eq({ first.n, second.n }, { 1, 0 })
			timers[1].fire()
			h.assert_eq({ first.n, second.n }, { 1, 0 }, "an older timer is not the second one's")
			timers[2].fire()
			h.assert_eq({ first.n, second.n }, { 1, 1 })
		end)
	end)

	h.it("runs at once when no timer can be armed", function()
		with_owed(false, function(owed)
			local calls, restore = counted()
			owed.owe(restore, 1)
			h.assert_eq(calls.n, 1)
			owed.settle()
			h.assert_eq(calls.n, 1)
		end)
	end)

	h.it("runs before each key that copies or pastes, and no other", function()
		for _, name in ipairs({ "KEY_LEFTCTRL", "KEY_RIGHTCTRL", "KEY_LEFTMETA", "KEY_RIGHTMETA", "KEY_INSERT", "KEY_COPY",
			"KEY_PASTE", "KEY_CUT" }) do
			with_owed(true, function(owed)
				local calls, restore = counted()
				owed.before_press(Codes[name])
				owed.owe(restore, 1)
				owed.before_press(Codes.KEY_A)
				h.assert_eq(calls.n, 0, name)
				owed.before_press(Codes[name])
				owed.before_press(Codes[name])
				h.assert_eq(calls.n, 1, name)
			end)
		end
	end)
end)
