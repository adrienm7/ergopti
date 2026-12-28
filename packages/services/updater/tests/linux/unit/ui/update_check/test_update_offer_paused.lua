--- tests/unit/updater/ui/update_check/test_update_offer_paused.lua

--- ==============================================================================
--- MODULE: Update Offer While Paused
--- DESCRIPTION:
--- An offer the dispatch would refuse opens no download window: nothing would
--- ever end its session, and a window left starting blocks every later one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.update_check.update_check_world")

helpers.describe("an update offered while the script is paused", function()
	for name, ctx in pairs({
		["a paused menu"] = { paused = true },
		["a live pause check"] = { is_paused = function() return true end },
		["a failing pause check"] = { is_paused = function() error("no pause owner") end },
	}) do
		helpers.it("opens no window and downloads nothing under " .. name, function()
			World.with(function(world)
				helpers.assert_eq(world.bridge.download_offered(world.updater, world.release, ctx), false)
				helpers.assert_eq({ #world.windows, #world.downloads }, { 0, 0 })
			end)
		end)
	end
end)
