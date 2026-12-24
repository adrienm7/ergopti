--- tests/unit/onboarding/test_privacy_settings_probe.lua

--- ==============================================================================
--- MODULE: Privacy settings probe (permissions-assistant-drag)
--- DESCRIPTION:
--- The assistant's statuses come from closed answers: the launcher's privacy
--- role, the system extension listing of the owned runtime's driver, and the
--- drag icon's arguments. A malformed answer must read failed, never
--- granted; Input Monitoring's « not decided yet » reads missing (field report
--- 2026-12-18: the row then offers Allow, not « macOS does not let the app
--- check »); the restart must reopen the app only after the launcher left.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("onboarding.adapters.privacy_settings_probe")
local DragPanel = require("onboarding.adapters.privacy_settings_drag_panel")
local Vhid = require("keyboard.adapters.runtime.vhid")

helpers.describe("privacy settings probe (permissions-assistant-drag)", function()
	helpers.it("maps the launcher's closed answers and refuses anything else", function()
		helpers.assert_eq(Probe.launcher_status(0, "granted\n"), "granted")
		helpers.assert_eq(Probe.launcher_status(0, "denied\n"), "missing")
		helpers.assert_eq(Probe.launcher_status(0, "unknown\n"), "missing", "not decided yet is not allowed yet")
		helpers.assert_eq(Probe.launcher_status(64, "granted\n"), "failed", "a refused role proves nothing")
		helpers.assert_eq(Probe.launcher_status(nil, ""), "failed")
		helpers.assert_eq(Probe.launcher_status(0, "granted and more"), "failed")
	end)

	helpers.it("reads the driver from the listing with the approval watch's verdict", function()
		local line = "*\t*\t" .. Vhid.TEAM_ID .. "\t" .. Vhid.EXTENSION_ID .. " (6.2.0/6.2.0)\tVHID\t[%s]"
		local listing = function(state) return "1 extension(s)\n" .. string.format(line, state) .. "\n" end
		helpers.assert_eq(Probe.driver_status(listing("activated enabled"), "6.2.0"), "granted")
		helpers.assert_eq(Probe.driver_status(listing("activated waiting for user"), "6.2.0"), "missing")
		helpers.assert_eq(Probe.driver_status(nil, "6.2.0"), "failed")
		helpers.assert_eq(Probe.driver_status(listing("activated enabled"), nil), "failed",
			"an unpinned version proves nothing")
	end)

	helpers.it("names the remap core's app bundle, the entry Input Monitoring lists", function()
		helpers.assert_true(Probe.remap_core_app_path():match("^/Library/Application Support/.+%.app$") ~= nil,
			Probe.remap_core_app_path())
	end)

	helpers.it("only the three app grants apply without the owned runtime", function()
		helpers.assert_true(Probe.applicable("accessibility"))
		helpers.assert_true(Probe.applicable("input_monitoring"))
		helpers.assert_true(Probe.applicable("screen_recording"))
		helpers.assert_true(not Probe.applicable("camera"))
	end)

	helpers.it("the relaunch waits for the launcher in a detached shell, then opens the app", function()
		local argv = Probe.relaunch_argv("/Applications/My App.app", "4242")
		helpers.assert_eq(argv[1], "-c")
		helpers.assert_true(argv[2]:find("kill -0 4242", 1, true) ~= nil, argv[2])
		helpers.assert_true(argv[2]:find("&)", 1, true) ~= nil, "the reopen is backgrounded")
		helpers.assert_true(argv[2]:find("My App", 1, true) == nil, "the path is an argument, never shell text")
		helpers.assert_eq(argv[3], "/Applications/My App.app")
		helpers.assert_true(Probe.relaunch_argv("/A.app", nil)[2]:find("sleep 3", 1, true) ~= nil)
	end)

	helpers.it("the drag icon passes its app and its point as separate arguments", function()
		local argv = DragPanel.argv("/Applications/A.app", 12, 34.25)
		helpers.assert_eq(table.concat(argv, "|"), "--permission-drag-panel|--app|/Applications/A.app|--at|12.0,34.2")
		helpers.assert_eq(table.concat(DragPanel.argv("/Applications/A.app", 12, 34.25, "4242"), "|"),
			"--permission-drag-panel|--app|/Applications/A.app|--at|12.0,34.2|--launcher|4242",
			"the icon passes a quit on to this launcher (drag-icon-passes-quit-on)")
		helpers.assert_throws(function() DragPanel.show("relative.app", 1, 2) end)
		helpers.assert_throws(function() DragPanel.point(0 / 0, 1) end, "a NaN point is refused")
	end)

	helpers.it("Allow's request calls back once macOS answered, and a launcher failure is no success", function()
		helpers.with_stub_scope({ "onboarding.adapters.privacy_settings_probe", "onboarding.adapters.accessibility_permission",
			"keyboard.adapters.karabiner.lease_helper" }, function()
			package.loaded["onboarding.adapters.accessibility_permission"] = { request_prompt = function() return true end }
			package.loaded["keyboard.adapters.karabiner.lease_helper"] = { resolve = function() return nil, "no helper" end }
			package.loaded["onboarding.adapters.privacy_settings_probe"] = nil
			local Fresh = require("onboarding.adapters.privacy_settings_probe")
			local answers = {}
			helpers.assert_true(Fresh.request("accessibility", function(ok) answers.accessibility = ok end))
			helpers.assert_true(answers.accessibility == true, "the Accessibility prompt answers at once")
			helpers.assert_eq(Fresh.request("input_monitoring", function(ok, detail) answers.input = { ok, detail } end), false)
			helpers.assert_true(answers.input[1] == false and answers.input[2] == "failed")
			helpers.assert_throws(function() Fresh.request("driver_extension", function() end) end)
		end)
	end)
end)
