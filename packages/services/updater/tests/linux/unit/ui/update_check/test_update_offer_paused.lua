--- tests/unit/updater/ui/update_check/test_update_offer_paused.lua

--- ==============================================================================
--- MODULE: Update Offer While Paused
--- DESCRIPTION:
--- A pause stops typing and the automatic checks, never an update the user asked
--- for (maintainer, 2026-12-29): the menu row downloads, installs and can be
--- canceled or tried again during a pause, as from the window.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.update_check.update_check_world")

local PAUSED = {
	["a paused menu"] = function(ctx) ctx.paused = true end,
	["a live pause check"] = function(ctx) ctx.is_paused = function() return true end end,
	["a failing pause check"] = function(ctx) ctx.is_paused = function() error("no pause owner") end end,
}

helpers.describe("an update asked for while the script is paused", function()
	for name, pause in pairs(PAUSED) do
		helpers.it("opens its window and downloads under " .. name, function()
			World.with(function(world)
				pause(world.ctx)
				helpers.assert_eq(world.offer(), true)
				helpers.assert_eq({ #world.windows, #world.downloads }, { 1, 1 })
				helpers.assert_eq(world.window.is_current(), true)
			end)
		end)
		helpers.it("installs when the pause begins during the download: " .. name, function()
			World.with(function(world)
				world.offer()
				pause(world.ctx)
				world.deliver("/tmp/update.tar.gz")
				helpers.assert_true(world.logged("success", "Update v2.0.0 installed.") ~= nil)
			end)
		end)
	end
end)
