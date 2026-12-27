--- tests/unit/updater/ui/update_check/test_review_update_check_assets.lua

--- ==============================================================================
--- MODULE: Update Check Window Assets (macOS)
--- DESCRIPTION:
--- The folder the window asks the builder to load its page from stays absolute
--- even when the shared tree is not found.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.updater.ui.update_check.update_check_fixture")

helpers.describe("update-check window: assets", function()
	helpers.it("never asks for a relative folder when the shared tree is not found", function()
		-- The stubbed path port resolves through the helpers, so the refusal goes there.
		local shared = helpers.shared
		helpers.shared = function(rel)
			if rel == "ui/update_check" then return nil end
			return shared(rel)
		end
		local ok, err = pcall(Fixture.with_host, function(Host, world)
			assert(Host.open(world.ctx) == true)
			helpers.assert_eq(world.options.assets_dir, "/")
		end)
		helpers.shared = shared
		assert(ok, err)
	end)
end)
