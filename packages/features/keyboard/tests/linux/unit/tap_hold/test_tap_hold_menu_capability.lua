--- tests/unit/keyboard/tap_hold/test_tap_hold_menu_capability.lua

--- ==============================================================================
--- MODULE: Linux Remap Capability, the hooks it refuses
--- DESCRIPTION:
--- The probe that grays the Tap-Holds submenu needs a hook that says both
--- whether it runs and in which mode: one missing either is refused at
--- registration, before it could answer for the capture.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("tap_hold (linux): the remap probe's hook", function()
	helpers.it("refuses a hook missing either reader, and anything that is no hook", function()
		local Capability = require("tap_hold.ui.remap_capability")
		local read = function() return true end
		for name, hook in pairs({ ["no mode"] = { isRunning = read }, ["no state"] = { get_mode = read },
			["a string"] = "hook", nothing = false }) do
			local ok, failure = pcall(Capability.register, hook or nil)
			helpers.assert_eq(ok, false, name)
			helpers.assert_true(tostring(failure):find("needs a keyboard hook", 1, true) ~= nil,
				name .. ": " .. tostring(failure))
		end
	end)
end)
