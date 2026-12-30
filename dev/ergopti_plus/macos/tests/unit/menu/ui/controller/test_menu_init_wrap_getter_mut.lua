--- tests/unit/menu/ui/controller/test_menu_init_wrap_getter_mut.lua

--- ==============================================================================
--- MODULE: Menu Controller Wrap Pair Getter
--- DESCRIPTION:
--- The boot loads the wrap text actions only for a shortcuts engine that can
--- take their pair getter.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.menu_init_world_mut")

local TEXT_ACTIONS = "shortcuts.engine.actions.text"

--- Boots and counts how often the wrap text actions were loaded.
--- @param with_setter boolean Whether the engine can take the getter.
--- @return number loads
local function loads_at_boot(with_setter)
	local loads = 0
	World.run(function(w)
		local actions = w.mods[TEXT_ACTIONS]
		if not with_setter then w.mods["shortcuts.engine"].set_wrap_pairs_getter = nil end
		w.mods[TEXT_ACTIONS] = nil
		local preload = package.preload[TEXT_ACTIONS]
		package.preload[TEXT_ACTIONS] = function()
			loads = loads + 1
			return actions
		end
		local ok, reason = pcall(w.start)
		package.preload[TEXT_ACTIONS] = preload
		if not ok then error(reason, 0) end
	end)
	return loads
end

helpers.describe("menu controller wrap pair getter", function()
	helpers.it("loads the text actions only when the engine takes their getter", function()
		helpers.assert_eq(loads_at_boot(true), 1)
		helpers.assert_eq(loads_at_boot(false), 0)
	end)
end)
