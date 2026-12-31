--- tests/unit/keyboard/tap_hold/test_capability.lua

--- ==============================================================================
--- MODULE: The Remap Runtime Capability Probe (Linux)
--- DESCRIPTION:
--- The tap-hold engine remaps only through a grabbed capture: the probe the
--- menu reads answers false while the capture is down or only observes, and
--- the idle loop's poll rebuilds the tray once each time that answer changes,
--- so the graying follows a keyboard that goes away or comes back.
--- ==============================================================================

local helpers = require("tests.helpers")

-- A manager whose engine started.
local STARTED = { is_initialized = function() return true end }

--- A keyboard hook double.
--- @param running boolean
--- @param mode string "intercept" or "observe".
--- @return table hook
local function hook(running, mode)
	local double = { running = running, mode = mode }
	double.isRunning = function() return double.running end
	double.get_mode = function() return double.mode end
	return double
end

--- Runs fn over a fresh probe module and an empty capability registry.
--- @param fn function fn(RemapCapability, Capabilities)
local function with_fresh(fn)
	local Capabilities = require("menu.engine.capabilities")
	local RemapCapability = require("tap_hold.ui.remap_capability")
	Capabilities._reset_for_test()
	RemapCapability._reset_for_test()
	local ok, err = pcall(fn, RemapCapability, Capabilities)
	Capabilities._reset_for_test()
	RemapCapability._reset_for_test()
	if not ok then error(err, 0) end
end

helpers.describe("tap_hold (linux): the remap runtime capability", function()
	helpers.it("answers available only while the capture runs grabbed", function()
		with_fresh(function(RemapCapability, Capabilities)
			local double = hook(true, "intercept")
			RemapCapability.register(double, STARTED)
			helpers.assert_eq(Capabilities.read("remap_runtime"), true)
			double.mode = "observe"
			helpers.assert_eq(Capabilities.read("remap_runtime"), false, "an observing capture remaps nothing")
			double.mode, double.running = "intercept", false
			helpers.assert_eq(Capabilities.read("remap_runtime"), false, "a stopped capture remaps nothing")
		end)
	end)

	helpers.it("rebuilds the tray once per change of the capture", function()
		with_fresh(function(RemapCapability)
			local double = hook(true, "intercept")
			RemapCapability.register(double, STARTED)
			local rebuilds = 0
			local function rebuild() rebuilds = rebuilds + 1 end
			helpers.assert_eq(RemapCapability.poll(rebuild), false)
			double.running = false
			helpers.assert_eq(RemapCapability.poll(rebuild), true, "the lost capture grays the menu")
			helpers.assert_eq(RemapCapability.poll(rebuild), false, "once")
			double.running = true
			helpers.assert_eq(RemapCapability.poll(rebuild), true, "the capture back restores it")
			helpers.assert_eq(rebuilds, 2)
		end)
	end)

	helpers.it("refuses a hook it cannot read, and another owner of the capability", function()
		with_fresh(function(RemapCapability, Capabilities)
			local ok_hook, hook_err = pcall(RemapCapability.register, {}, STARTED)
			helpers.assert_eq(ok_hook, false, "a hook without isRunning() and get_mode() is refused")
			helpers.assert_true(tostring(hook_err):find("needs a keyboard hook", 1, true) ~= nil, tostring(hook_err))
			-- The daemon run again in one Lua state replaces its own probe.
			RemapCapability.register(hook(true, "intercept"), STARTED)
			local second = hook(false, "intercept")
			RemapCapability.register(second, STARTED)
			helpers.assert_eq(Capabilities.read("remap_runtime"), false, "the second run's hook answers")
			local ok_owner, owner_err = pcall(Capabilities.register, "remap_runtime", "another.owner",
				function() return true end)
			helpers.assert_eq(ok_owner, false, "two owners cannot answer for one engine")
			helpers.assert_true(tostring(owner_err):find("is already probed by", 1, true) ~= nil, tostring(owner_err))
		end)
	end)
end)
