--- tests/meta/runloop/test_accessibility_checked_before_input.lua

--- ==============================================================================
--- MODULE: The boot never waits for Accessibility
--- DESCRIPTION:
--- v0.0.0-dev.128 armed its taps without the permission and died; the boot then
--- waited for the grant, and a user who refused had no app. The taps wait at the
--- gate instead, and the rest of the boot runs. The whole boot is replayed by
--- tests/e2e/boot (boot-without-accessibility); this guard reads init.lua for the
--- orders a headless boot cannot show (accessibility-before-eventtaps).
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("root boot: Accessibility before input owners (accessibility-before-eventtaps)", function()
	local source = helpers.read_driver_unit("local function finish_boot_after_onboarding()")

	--- The offset of a text that must exist.
	local function at(text, from)
		local found = source:find(text, from or 1, true)
		helpers.assert_true(found ~= nil, "init.lua must hold: " .. text)
		return found
	end

	helpers.it("settles the gate before the first module that starts a tap as it loads", function()
		local close_at = at('if AccessibilityPermission.is_trusted() == false then EventTapGate.close(')
		helpers.assert_true(close_at < at('require("gestures.engine")'))
		helpers.assert_true(close_at < at('require("hotstrings.engine.expander")'))
	end)

	helpers.it("runs the rest of the boot without the permission (boot-without-accessibility)", function()
		local boot_at = at("local function finish_boot_after_onboarding()")
		local query_at = at("AccessibilityPermission.is_trusted()", boot_at)
		local input_at = at("StartupTransaction.run({", boot_at)
		local stage = source:sub(query_at, input_at)
		-- Only an unreadable state stops the boot, naming the permission.
		local _, exits = stage:gsub("emergency_exit_after_runtime_failure%(", "")
		helpers.assert_eq(exits, 1, "a missing permission must not end the boot")
		helpers.assert_true(stage:find('"startup.accessibility_required")', 1, true) ~= nil)
		helpers.assert_true(stage:find("if accessibility_trusted ~= true then", 1, true) == nil,
			"no branch returns while the permission is missing")
		helpers.assert_true(stage:find("AccessibilityMonitor.start({", 1, true) ~= nil,
			"a later grant or removal is followed")
	end)

	helpers.it("counts a grant only once the stale entry's reset cannot revoke it", function()
		at("may_open = function() return not AccessibilityWait.is_waiting() end")
		at("on_trusted = AccessibilityMonitor.check")
	end)

	helpers.it("starts the input owners outside the wait's poll callback", function()
		-- Field report 2026-12-18: work resumed inside the poll held it 1185 ms.
		at('deferred_work").after(0, fn, "accessibility_wait.granted")')
	end)
end)
