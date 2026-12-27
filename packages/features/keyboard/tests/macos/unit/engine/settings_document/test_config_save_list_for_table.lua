--- tests/unit/keyboard/engine/settings_document/test_config_save_list_for_table.lua

--- ==============================================================================
--- MODULE: Remap Settings Over a List Where a Table Belongs
--- DESCRIPTION:
--- A save that must write into `[karabiner]` while the file holds a list there is
--- refused at once: the log never says that the file is rewritten whole and its
--- comments lost, since nothing is written.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.settings_document.settings_world")

local REFUSED = "User config candidate for '" .. World.TAP_HOLD
	.. "' refused: the candidate could not be encoded as TOML."

helpers.describe("saving the Karabiner switch over a list", function()
	for _, list in ipairs({ "[]", "[1]", "[\"on\"]" }) do
		helpers.it("refuses " .. list .. " without announcing a rewrite", function()
			local source = "# mine\nkarabiner = " .. list .. "\n" .. World.META
			World.with(source, nil, function(world)
				local state = world.config.build_default_state(World.KEYS, World.COMBOS)
				state.enabled = false
				helpers.assert_eq({ World.save(world, state) }, { false })
				helpers.assert_eq(World.said(world), { "error karabiner " .. REFUSED })
				helpers.assert_eq(world.writes, {})
				helpers.assert_eq(world.files[World.TAP_HOLD], source)
			end)
		end)
	end
end)
