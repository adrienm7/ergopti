--- tests/unit/updater/engine/test_update_auto_check_minimum_system.lua

--- ==============================================================================
--- MODULE: Automatic Update Check, Minimum System (macOS)
--- DESCRIPTION:
--- A Mac below a release's minimum system was offered it, and Sparkle or macOS
--- then refused what the user had accepted (2026-12-22). The check offers the
--- newest release this Mac can run, and names the one it withheld.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.updater.auto_check_fixture")
local MAC_ASSETS, SEED, T0 = Fixture.MAC_ASSETS, Fixture.SEED, Fixture.T0
local build, fire, check_now = Fixture.build, Fixture.fire, Fixture.check_now

helpers.describe("updater.auto_check (macOS): a release this Mac cannot run is withheld", function()
	local LIST = '[{"tag_name":"v1.4.0","prerelease":false,"published_at":"2027-01-10T10:00:00Z",'
		.. '"body":"Minimum system: macOS 12.3, WebView2 99.0",' .. MAC_ASSETS .. '},'
		.. '{"tag_name":"v1.3.1","prerelease":false,"published_at":"2027-01-09T10:00:00Z",'
		.. '"body":"Minimum system: macOS 11.0",' .. MAC_ASSETS .. '}]'

	--- Runs one callback on a Mac of a given version.
	local function on_macos(version, callback)
		local Updater = require("updater.engine")
		local real = Updater.system_version
		Updater.system_version = function() return version end
		local ok, err = pcall(callback)
		Updater.system_version = real
		if not ok then error(err, 0) end
	end

	helpers.it("a background check announces the newest release this Mac can run", function()
		for _, case in ipairs({ { "11.7.0", "v1.3.1" }, { "12.3.0", "v1.4.0" } }) do
			on_macos(case[1], function()
				local ctx = build({ now = T0, record = { seed = SEED },
					responses = { { ok = true, status = 200, body = LIST, headers = {} } } })
				helpers.assert_true(ctx.owner.start())
				ctx.clock.now = ctx.clock.now + ctx.timing.boot_check_delay_sec
				fire(ctx)
				helpers.assert_eq(ctx.announced, { case[2] })
				helpers.assert_true(ctx.owner.stop())
			end)
		end
	end)

	helpers.it("a manual check names the withheld release and what it needs", function()
		on_macos("11.7.0", function()
			local ctx = build({ now = T0, record = { seed = SEED },
				responses = { { ok = true, status = 200, body = LIST, headers = {} } } })
			local answers = check_now(ctx, "dev")
			helpers.assert_eq(answers[1].latest, "v1.3.1")
			helpers.assert_eq(answers[1].withheld,
				{ tag = "v1.4.0", name = "macOS", minimum = "12.3", current = "11.7.0" })
			helpers.assert_eq(ctx.owner.latest().tag, "v1.3.1", "the About row names the one it can run")
		end)
	end)

	helpers.it("a 304 answered from the stored copy still withholds it", function()
		on_macos("11.7.0", function()
			local first = build({ now = T0, record = { seed = SEED },
				responses = { { ok = true, status = 200, body = LIST, headers = { etag = '"list"' } } } })
			check_now(first, "main")
			local ctx = build({ now = T0, record = { seed = SEED }, list_copy = first.values[first.list_key],
				responses = { { ok = false, status = 304, headers = {} } } })
			helpers.assert_eq(check_now(ctx, "main")[1].latest, "v1.3.1")
		end)
	end)
end)
