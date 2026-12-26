--- tests/unit/apps/test_picker_successor_mutation.lua

--- ==============================================================================
--- MODULE: Application Picker Successor Guards
--- DESCRIPTION:
--- A chooser opened while the previous one is still being released keeps its
--- own ownership, and the menu build time of apps/engine/picker.lua is reported
--- in milliseconds.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.picker_mutation_fixture")

local with_picker = Fixture.with_picker
local messages = Fixture.messages
local build = Fixture.build
local add = Fixture.add
local finish = Fixture.finish

helpers.describe("picker successor chooser", function()
	helpers.it("accepts the choice of a chooser opened by the previous selection", function()
		with_picker(function(picker, world)
			local rows, applied = nil, {}
			rows = picker.build_menu({}, function(apps)
				applied[#applied + 1] = apps
				-- The settings callback opens the picker again before the first chooser is released.
				if #applied == 1 then add(rows) end
			end)
			add(rows)
			finish(world, 1, "/A/a.app")
			world.choosers[1].callback({ text = "a", appPath = "/A/a.app" })
			helpers.assert_eq(#world.choosers, 2)
			helpers.assert_eq(world.choosers[1].deleted, 1)
			world.choosers[2].callback({ text = "b", appPath = "/A/b.app" })
			helpers.assert_eq(#applied, 2, "the successor's selection is applied")
			helpers.assert_eq(applied[2], { { name = "b", appPath = "/A/b.app" } })
			helpers.assert_eq(world.choosers[2].deleted, 1)
		end)
	end)

	helpers.it("reports the menu build time in milliseconds", function()
		with_picker(function(picker, world)
			local elapsed_ns = 0
			_G.hs.timer.absoluteTime = function()
				local now = elapsed_ns
				-- 200 s between the two readings, so that a wrong divisor shows at one decimal.
				elapsed_ns = elapsed_ns + 200000000000
				return now
			end
			build(picker, world, {})
			local lines = messages(world, "info")
			helpers.assert_eq(lines[#lines],
				"Application exclusion menu built successfully (0 excluded app(s), 200000.0 ms).")
		end)
	end)
end)
