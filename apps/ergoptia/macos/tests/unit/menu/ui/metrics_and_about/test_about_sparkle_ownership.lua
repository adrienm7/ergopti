--- tests/unit/menu/ui/metrics_and_about/test_about_sparkle_ownership.lua

--- ==============================================================================
--- MODULE: Regression — Sparkle is the only macOS update installer
--- DESCRIPTION:
--- The About menu used to fetch the full archive into Lua memory, unzip it, and
--- rename the nested Hammerspoon bundle without authenticating the artifact.
--- The menu may now request a native check, but it must own no install primitive.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("menu_about: Sparkle owns every update mutation", function()
	helpers.it("contains only the narrow native update command", function()
		local source = helpers.read_driver_source('local UpdateLauncher = require("updater.adapters.update_launcher")')
		helpers.assert_true(source ~= nil, "menu_about.lua source must be locatable")
		local code = source:gsub("%-%-[^\n]*", "")

		-- Which row or window asks Sparkle is covered behaviourally by
		-- test_menu_about_check_row.lua and test_update_check_window.lua; here the
		-- install itself must still be delegated to the launcher.
		helpers.assert_true(
			code:find("UpdateLauncher.request_install(", 1, true) ~= nil,
			"every install must be delegated to the native Sparkle controller"
		)
		for _, forbidden in ipairs({
			"hs.http.asyncGet",
			"TaskLifecycle",
			"io.open",
			"os.rename",
			"hs.reload",
			"temporaryDirectory",
			"_active_tasks",
		}) do
			helpers.assert_true(
				code:find(forbidden, 1, true) == nil,
				"the Lua update menu must not retain installer primitive: " .. forbidden
			)
		end
	end)

	helpers.it("leaves no Lua update network or timer owner", function()
		local source = helpers.read_driver_source("function M.releases_page_url")
		helpers.assert_true(source ~= nil, "updater/engine/init.lua source must be locatable")
		local code = source:gsub("%-%-[^\n]*", "")

		for _, forbidden in ipairs({
			"hs.http",
			"TimerScheduler",
			"NetworkInfo",
			"ReleaseParser",
			"start_background_checks",
			"restart_background_checks",
		}) do
			helpers.assert_true(
				code:find(forbidden, 1, true) == nil,
				"the packaged identity facade must not retain updater owner: " .. forbidden
			)
		end
	end)
end)
