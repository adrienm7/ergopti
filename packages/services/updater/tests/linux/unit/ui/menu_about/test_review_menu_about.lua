--- tests/unit/updater/ui/menu_about/test_review_menu_about.lua

--- ==============================================================================
--- MODULE: About Submenu Removal Currency Tests
--- DESCRIPTION:
--- The last currency answer before the removal transaction stands on its own:
--- a refusal there runs nothing and is reported to the click.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.menu_about.menu_about_world")

helpers.describe("About removal currency before the transaction", function()
	helpers.it("runs nothing when only the last currency answer refuses", function()
		World.with(function(world)
			local commands
			local renderer = world.renderer
			local group = renderer.build
			renderer.build = function(name, label, a, b, ctx, providers)
				commands = ctx.commands
				return group(name, label, a, b, ctx, providers)
			end
			world.about.build(world.ctx)
			local answers = 0
			world.caption_current = function()
				answers = answers + 1
				return answers ~= 6
			end
			helpers.assert_eq(commands.uninstall(), false)
			helpers.assert_eq(#world.runs, 0)
		end)
	end)
end)
