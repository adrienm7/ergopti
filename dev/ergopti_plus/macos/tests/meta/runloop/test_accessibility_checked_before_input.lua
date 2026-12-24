--- tests/meta/runloop/test_accessibility_checked_before_input.lua

--- ==============================================================================
--- MODULE: Accessibility is checked before the first eventtap
--- DESCRIPTION:
--- v0.0.0-dev.128 on a Mac whose onboarding was skipped (config.toml already
--- present) reached the input pre-start transaction without Accessibility trust
--- for the packaged runtime. The script-control eventtap never enabled, the
--- transaction refused, and boot died with a generic cause. Root boot cannot be
--- loaded headlessly, so this guard reads init.lua (accessibility-before-eventtaps).
---
--- Exiting with instructions then left users stuck: each ad hoc signed build
--- invalidates the grant while System Settings still shows it checked. Boot
--- now waits for the grant and runs itself again (accessibility-wait-resumes).
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("root boot: Accessibility before input owners (accessibility-before-eventtaps)", function()
	local source = helpers.read_driver_unit("local function finish_boot_after_onboarding()")

	--- Returns the post-onboarding boot body and the offsets inside it.
	local function boot_body()
		helpers.assert_true(type(source) == "string" and source ~= "",
			"root init.lua must remain discoverable by its post-onboarding boot function")
		local boot_at = source:find("local function finish_boot_after_onboarding()", 1, true)
		local input_at = source:find("StartupTransaction.run({", boot_at, true)
		helpers.assert_true(boot_at ~= nil and input_at ~= nil, "boot body and first input owner must exist")
		return source:sub(boot_at, input_at), boot_at, input_at
	end

	helpers.it("settles trust before arming any eventtap and stops while untrusted", function()
		local body = boot_body()
		local query_at = body:find("AccessibilityPermission.is_trusted()", 1, true)
		local wait_at = body:find("AccessibilityWait.start({", 1, true)
		helpers.assert_true(query_at ~= nil and wait_at ~= nil and query_at < wait_at,
			"the trust query must precede the wait")
		helpers.assert_true(body:sub(wait_at):find("\n\treturn\nend", 1, true) ~= nil,
			"an untrusted boot must stop instead of falling through to the eventtaps")
		helpers.assert_true(body:find('"startup.accessibility_required")', 1, true) ~= nil,
			"a failed query must name the permission to the user")
	end)

	helpers.it("shows the wait's own menu and never ends it (accessibility-wait-no-deadline)", function()
		local body = boot_body()
		local wait_at = body:find("AccessibilityWait.start({", 1, true)
		helpers.assert_true(body:find("WaitMenu.show(WaitMenu.production_deps({", wait_at, true) ~= nil,
			"a waiting boot must show its menu-bar item")
		helpers.assert_true(body:find("on_timeout", 1, true) == nil, "the wait must have no end of its own")
		local trusted_at = body:find("on_trusted = function()", 1, true)
		local starting_at = body:find('accessibility_menu").starting(', trusted_at, true)
		helpers.assert_true(starting_at ~= nil and starting_at < body:find("xpcall(finish_boot_after_onboarding",
			trusted_at, true), "the waiting rows must be gone before the rest of the boot runs")
	end)

	helpers.it("resumes the whole boot once trusted instead of exiting (accessibility-wait-resumes)", function()
		local body = boot_body()
		local trusted_at = body:find("on_trusted = function()", 1, true)
		helpers.assert_true(trusted_at ~= nil
			and body:find("xpcall(finish_boot_after_onboarding, debug.traceback)", trusted_at, true) ~= nil
			and body:find('emergency_exit_after_runtime_failure("boot", resumed_error)', trusted_at, true) ~= nil,
			"a granted permission must run the post-onboarding boot again under the boot guard")
		helpers.assert_true(body:find("permission = AccessibilityPermission", 1, true) ~= nil,
			"the wait must use the real permission adapter")
		-- issue #104: the resumed run reopened its own stage and warned at every grant.
		helpers.assert_true(body:find('Boot.stage_once("Accessibility permission")', 1, true) ~= nil
			and body:find('Boot.stage("Accessibility permission")', 1, true) == nil,
			"the boot that resumes inside the Accessibility stage must resume it, not open it again")
	end)

	-- Field report 2026-12-18: the user's 220 s grant was judged as boot time,
	-- and the resumed boot ran inside the poll timer's callback (1185 ms hold).
	helpers.it("leaves the user's wait out of the boot time and resumes outside the poll", function()
		local body = boot_body()
		local wait_at = body:find("AccessibilityWait.start({", 1, true)
		local pause_at = body:find('Boot.pause_for_user("Accessibility permission")', 1, true)
		helpers.assert_true(pause_at ~= nil and wait_at < pause_at,
			"the boot clock must pause once the wait has started")
		local trusted_at = body:find("on_trusted = function()", 1, true)
		local resume_at = body:find("Boot.resume_after_user()", trusted_at, true)
		local finish_at = body:find("xpcall(finish_boot_after_onboarding, debug.traceback)", trusted_at, true)
		helpers.assert_true(resume_at ~= nil and resume_at < finish_at,
			"the clock must resume before the rest of the boot runs")
		local defer_at = body:find("defer = function(fn)", wait_at, true)
		helpers.assert_true(defer_at ~= nil and defer_at < trusted_at
			and body:find('deferred_work").after(0, fn,', defer_at, true) ~= nil,
			"the wait must hand the boot continuation to the deferred work queue")
	end)
end)
