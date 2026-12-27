--- tests/unit/updater/ui/update_check/test_review_update_offer.lua

--- ==============================================================================
--- MODULE: Update Offer Reentry Tests
--- DESCRIPTION:
--- What an offer's window may read before its first attempt, and an install
--- answer that arrives after the attempt it belongs to already ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.update_check.update_check_world")

helpers.describe("update offer before and after its attempt", function()
	helpers.it("classifies no failed download before any attempt ran", function()
		World.with(function(world)
			local window = package.loaded["updater.ui.download_window.bridge"]
			local show, classified = window.show, nil
			window.show = function(opts)
				classified = opts.classify_failure()
				return show(opts)
			end
			helpers.assert_true(world.offer())
			helpers.assert_eq(classified, false)
		end)
	end)

	helpers.it("ends an attempt once when the download answers again during the install", function()
		World.with(function(world)
			local completed
			world.updater.install_update_async = function(_, on_installed)
				completed = on_installed
				return true
			end
			helpers.assert_true(world.offer())
			world.deliver("/tmp/update.tar.gz")
			world.deliver(nil, "transfer closed", "download")
			completed(true)
			helpers.assert_eq(#world.finished, 1)
			helpers.assert_eq(#world.completed, 1)
			helpers.assert_eq(world.completed[1].ok, false)
		end)
	end)
end)
