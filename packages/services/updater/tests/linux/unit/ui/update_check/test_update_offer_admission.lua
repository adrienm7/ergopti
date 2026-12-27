--- tests/unit/updater/ui/update_check/test_update_offer_admission.lua

--- ==============================================================================
--- MODULE: Update Offer Admission Tests
--- DESCRIPTION:
--- Which release may be downloaded from the window or the tray, and what keeps
--- that consent valid while the download window is open: the exact cached
--- release, its channel, no pause and no newer offer.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.update_check.update_check_world")
local AppImage = require("updater.engine.appimage_update")
local Origin = require("updater.engine.install_origin")

--- A started offer, its window options at world.window.
local function offered(body)
	World.with(function(world)
		helpers.assert_eq(world.offer(), true)
		body(world)
	end)
end

local CHANGES = {
	cancelled_elsewhere = function(world) world.bridge.open(world.ctx) end,
	replaced_cache = function(world) world.release = { tag = "v2.0.0", download_url = "https://x.invalid/a",
		checksum_url = "https://x.invalid/s" } end,
	retagged = function(world) world.release.tag = "v2.0.1" end,
	moved = function(world) world.release.download_url = "https://x.invalid/b" end,
	resummed = function(world) world.release.checksum_url = "https://x.invalid/t" end,
	channel = function(world) world.channel = "main" end,
}

helpers.describe("update offer admission", function()
	helpers.it("refuses anything but the exact cached release of an installed build", function()
		World.with(function(world)
			helpers.assert_eq(world.bridge.download_offered(world.updater, nil, world.ctx), false)
			helpers.assert_eq(world.bridge.download_offered(world.updater, "v2.0.0", world.ctx), false)
			local copy = { tag = "v2.0.0", download_url = "https://x.invalid/a" }
			helpers.assert_eq(world.bridge.download_offered(world.updater, copy, world.ctx), false)
			world.source_run = true
			helpers.assert_eq(world.offer(), false)
			world.release = nil
			helpers.assert_eq(world.offer(), false)
			helpers.assert_eq(#world.windows + #world.downloads, 0)
		end)
	end)

	helpers.it("refuses a release read from the public feed and says why", function()
		World.with(function(world)
			world.release.check_only = true
			helpers.assert_eq(world.offer(), false)
			helpers.assert_true(world.logged("info",
				"Update refused: the release was found through the public feed, which names no installable asset.") ~= nil)
			helpers.assert_eq(#world.windows + #world.downloads, 0)
			world.release.check_only = "no"
			helpers.assert_eq(world.offer(), true)
		end)
	end)

	helpers.it("leaves a package and a refused AppImage to their own updater", function()
		local refusal = next(AppImage.REFUSAL_KEYS)
		for _, case in ipairs({ { "flatpak" }, { "appimage", refusal } }) do
			helpers.assert_true(Origin.update_blocked_key(case[1], case[2]) ~= nil, case[1])
			World.with(function(world)
				world.updater.installation_kind = function() return case[1] end
				world.updater.installation_refusal = function() return case[2] end
				helpers.assert_eq(world.offer(), false)
				helpers.assert_true(world.logged("info", "Update refused: this " .. case[1]
					.. " installation is updated by its own updater.") ~= nil)
				helpers.assert_eq(#world.downloads, 0)
			end)
		end
		World.with(function(world)
			world.updater.installation_kind = function() return "appimage" end
			helpers.assert_eq(world.offer(), true)
		end)
	end)

	helpers.it("waits while the updater is busy", function()
		for state, admitted in pairs({ checking = false, downloading = false, installing = false,
			idle = true, available = true }) do
			World.with(function(world)
				world.state = state
				helpers.assert_eq(world.offer(), admitted, state)
				helpers.assert_eq(#world.downloads, admitted and 1 or 0, state)
			end)
		end
	end)

	helpers.it("opens the app update window of this release and downloads its address", function()
		offered(function(world)
			local Identifiers = require("core.text.engine.identifiers")
			helpers.assert_eq(world.window.kind, "app_update")
			helpers.assert_eq(world.window.label, Identifiers.app.display_name .. " v2.0.0")
			helpers.assert_eq(world.downloads[1].url, "https://x.invalid/a")
			helpers.assert_eq(world.window.on_diagnostics, world.ctx.on_open_today_log)
			helpers.assert_true(world.logged("start", "Downloading the update v2.0.0…") ~= nil)
			helpers.assert_nil(world.logged("warn",
				"The download window could not open; the update downloads and installs without it."))
		end)
	end)

	helpers.it("needs no menu context", function()
		World.with(function(world)
			helpers.assert_eq(world.bridge.download_offered(world.updater, world.release, "menu"), true)
			helpers.assert_eq(world.window.is_current(), true)
			helpers.assert_eq(world.window.can_open_diagnostics(), false)
		end)
	end)
end)

helpers.describe("update offer consent", function()
	for name, change in pairs(CHANGES) do
		helpers.it("is withdrawn: " .. name, function()
			offered(function(world)
				helpers.assert_eq(world.window.is_current(), true)
				change(world)
				helpers.assert_eq(world.window.is_current(), false)
			end)
		end)
		helpers.it("is withdrawn while the pause is asked: " .. name, function()
			World.with(function(world)
				world.ctx.is_paused = function()
					if world.during then
						local act = world.during
						world.during = nil
						act(world)
					end
					return false
				end
				world.offer()
				world.during = change
				helpers.assert_eq(world.window.is_current(), false)
			end)
		end)
	end

	helpers.it("is withdrawn on a source run", function()
		offered(function(world)
			world.source_run = true
			helpers.assert_eq(world.window.is_current(), false)
		end)
	end)

	helpers.it("needs a pause owner that answers exactly unpaused", function()
		for _, case in ipairs({ { function() return false end, true }, { function() return true end, false },
			{ function() return nil end, false }, { function() error("gone") end, false } }) do
			offered(function(world)
				world.ctx.is_paused = case[1]
				helpers.assert_eq(world.window.is_current(), case[2])
			end)
		end
		for paused, current in pairs({ [true] = false, [false] = true, yes = true }) do
			offered(function(world)
				world.ctx.paused = paused
				helpers.assert_eq(world.window.is_current(), current)
			end)
		end
	end)

	helpers.it("a newer offer takes the consent of the older one", function()
		offered(function(world)
			local first = world.window
			world.offer()
			helpers.assert_eq(first.is_current(), false)
			helpers.assert_eq(world.window.is_current(), true)
		end)
	end)
end)
