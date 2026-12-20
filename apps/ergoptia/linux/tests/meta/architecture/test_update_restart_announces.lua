--- tests/meta/architecture/test_update_restart_announces.lua

--- ==============================================================================
--- MODULE: The Update Restart Announces Itself
--- DESCRIPTION:
--- The About row's « restart to finish install » and the Versions window restart
--- the daemon on the release just installed, through restart_on_installed_release,
--- not through the reload owner that shows « Rechargement… »: the click looked
--- ignored until the new daemon's tray appeared (menu-live-apply-2026-12-04).
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("Linux update restart shows the reload notice (menu-live-apply-2026-12-04)", function()
	helpers.it("announces once the restart was taken over, before a relay quits", function()
		local source, err = helpers.read_driver_unit("local function restart_on_installed_release")
		helpers.assert_true(source ~= nil, tostring(err))
		local start = source:find("local function restart_on_installed_release", 1, true)
		local finish = source:find("\nend\n", start, true)
		helpers.assert_true(finish ~= nil, "the restart function must end")
		local body = source:sub(start, finish)
		local announce = body:find("pcall(announce_reload)", 1, true)
		local guarded = body:find("if how ~= nil then", 1, true)
		local relay = body:find('if how == "relay" then shutdown.request', 1, true)
		helpers.assert_true(guarded ~= nil and announce ~= nil and relay ~= nil
			and guarded < announce and announce < relay,
			"a started restart is announced before the relay quits this daemon; a refused one is not")
		helpers.assert_true(source:find("announce = announce_reload", 1, true) ~= nil,
			"the reload owner and the update restart share one notice")
	end)
end)

return true
