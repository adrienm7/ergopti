--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_healthy.lua

--- ==============================================================================
--- MODULE: Healthy Boot Tests
--- DESCRIPTION:
--- Runs the real init.lua in a world where every dependency answers, and pins
--- what a healthy start does: the input owners it arms, the order, what it
--- records as ready.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

helpers.describe("healthy boot", function()
	helpers.it("arms the keyboard owners, then records itself ready, without any exit", function()
		local world = World.booted()
		helpers.assert_eq(#world.exits, 0)
		helpers.assert_eq(#world.dialogs, 0)
		helpers.assert_eq(table.concat(world:order({ "shortcuts.engine.start",
			"shortcuts.engine.start_script_control", "hotstrings.engine.expander.start",
			"keyboard.engine.init", "menu.ui.start", "core.fs.engine.file_watchers.start" }), " > "),
			"shortcuts.engine.start > shortcuts.engine.start_script_control > "
				.. "hotstrings.engine.expander.start > keyboard.engine.init > menu.ui.start > "
				.. "core.fs.engine.file_watchers.start")
		local ready = world:calls("core.fs.adapters.storage.set")
		helpers.assert_eq(ready[1][2], false, "a boot starts as not ready")
		helpers.assert_eq(ready[#ready][2], true)
		helpers.assert_eq(world.logged(world, "error", ""), nil)
	end)
end)
