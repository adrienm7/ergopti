--- tests/unit/platform/input/adapters/test_hotkey_registrar_loan.lua

--- ==============================================================================
--- MODULE: Hotkey Registrar, A Chord Lent To macOS
--- DESCRIPTION:
--- The driver types a chord of macOS that the user has on an action: the hotkey
--- is off while it is typed, comes back by itself, and follows its owner when it
--- is switched meanwhile.
--- ==============================================================================

local helpers = require("tests.helpers")
local Hotkeys = require("tests.support.platform.input_adapters_hotkeys")

-- Loaded before a case takes the file system of Hammerspoon away.
require("core.timing.engine.timings")

local assert_eq = helpers.assert_eq
local MODS = { "ctrl", "cmd" }

--- Runs a case with Ctrl+Cmd+Space bound and the timers in hand.
--- @param body function Receives (registrar, native, handle, timers).
local function with_chord(body)
	local timers = { armed = true }
	helpers.with_fresh_modules({ "core.events.timer_scheduler", "platform.input.hotkey_loan" }, function()
		package.loaded["core.events.timer_scheduler"] = { after = function(delay, callback)
			timers[#timers + 1] = { delay = delay, fire = callback }
			return timers[#timers], timers.armed
		end }
		Hotkeys.with_registrar(function(registrar, native)
			local handle = registrar.bind("Ctrl+Cmd+Space", function() return "ran" end)
			body(registrar, native, handle, timers)
		end)
	end)
end

helpers.describe("a chord lent to macOS", function()
	helpers.it("leaves the hotkey off for the time of the chord, then turns it on", function()
		with_chord(function(registrar, native, _, timers)
			registrar.bind("Ctrl+Space", function() return "other" end)
			assert_eq(registrar.lend(MODS, "space"), true)
			assert_eq({ native.press(1), native.press(2) }, { "not delivered", "other" })
			assert_eq(#timers, 1)
			assert_eq(timers[1].delay > 0, true)
			timers[1].fire()
			assert_eq(native.press(1), "ran")
			assert_eq(native.logger.count("error"), 0)
		end)
	end)

	helpers.it("has nothing to wait for when no hotkey holds the chord", function()
		with_chord(function(registrar, native, handle, timers)
			assert_eq(registrar.lend(MODS, "a"), true)
			registrar.setEnabled(handle, false)
			assert_eq(registrar.lend(MODS, "space"), true)
			assert_eq({ #timers, native.hotkeys[1].calls }, { 0, { "disable" } })
			assert_eq(registrar.lend(MODS, "no such key"), false)
		end)
	end)

	helpers.it("keeps the time of the last loan", function()
		with_chord(function(registrar, native, _, timers)
			registrar.lend(MODS, "space")
			registrar.lend(MODS, "space")
			timers[1].fire()
			assert_eq(native.press(1), "not delivered", "the second chord is still being typed")
			timers[2].fire()
			assert_eq(native.press(1), "ran")
		end)
	end)

	helpers.it("follows the owner that switches or releases the hotkey meanwhile", function()
		with_chord(function(registrar, native, handle, timers)
			registrar.lend(MODS, "space")
			registrar.setEnabled(handle, false)
			timers[1].fire()
			assert_eq(native.press(1), "not delivered", "its owner turned it off")
			registrar.setEnabled(handle, true)
			registrar.lend(MODS, "space")
			registrar.unbind(handle)
			timers[2].fire()
			assert_eq({ native.hotkeys[1].deleted, native.hotkeys[1].enabled }, { true, false })
		end)
	end)

end)

helpers.describe("a chord macOS does not lend simply", function()
	helpers.it("waits for the permission like any other hotkey", function()
		with_chord(function(registrar, native, _, timers)
			registrar.lend(MODS, "space")
			native.gate.close("test")
			timers[1].fire()
			assert_eq(native.hotkeys[1].enabled, false, "the permission is gone")
			native.gate.open("test")
			assert_eq(native.press(1), "ran")
		end)
	end)

	helpers.it("says no, with the hotkey still there, when macOS does not let it go", function()
		with_chord(function(registrar, native)
			for _, refusal in ipairs({ function() return nil end, function() return false end,
				function() error("no", 0) end }) do
				native.hooks.disable = refusal
				assert_eq(registrar.lend(MODS, "space"), false)
				assert_eq(native.press(1), "ran")
			end
			assert_eq(native.logger.count("error", "could not be turned off"), 3)
		end)
	end)

	helpers.it("says no when nothing would turn the hotkey on again", function()
		with_chord(function(registrar, native, _, timers)
			timers.armed = false
			assert_eq(registrar.lend(MODS, "space"), false)
			assert_eq(native.logger.count("error", "the chord is not lent"), 1)
			assert_eq(native.press(1), "ran")
		end)
	end)

	helpers.it("says no to a key this layout does not have, and why", function()
		with_chord(function(registrar, native)
			assert_eq(registrar.lend(MODS, "no_such_key"), false)
			assert_eq(native.logger.count("error", "cannot be lent"), 1)
		end)
	end)

	helpers.it("says so when macOS does not turn it on again, and its owner can", function()
		with_chord(function(registrar, native, handle, timers)
			registrar.lend(MODS, "space")
			native.hooks.enable = function() return nil end
			timers[1].fire()
			assert_eq(native.logger.count("error", "did not turn on again"), 1)
			native.hooks.enable = nil
			assert_eq(registrar.setEnabled(handle, true), true)
			assert_eq(native.press(1), "ran")
		end)
	end)
end)
