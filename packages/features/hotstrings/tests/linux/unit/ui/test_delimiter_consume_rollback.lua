--- tests/unit/hotstrings/ui/test_delimiter_consume_rollback.lua

--- ==============================================================================
--- MODULE: Unsaved Delimiter Consumption
--- DESCRIPTION:
--- A consumption change that config.toml refuses is undone, as a tick is.
---
--- ROOT CAUSE ENCODED: the rollback saved the ticks and the user's delimiters,
--- never whether each shipped delimiter is consumed, so the refused choice
--- stayed in force while the log said it was rolled back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local at = World.at

local function rows_of(world) return at(world.rows(), "menu.hotstrings.params", "menu.hotstrings.word_expanders").menu end

helpers.describe("unsaved delimiter consumption (linux)", function()
	helpers.it("puts the consumption back after a click that cannot be saved", function()
		World.run(function(world) world.answers.persist_terminators = false end, function(world)
			at(rows_of(world), "menu.hotstrings.consumed_delimiters", "terminators.label_comma").fn()
			helpers.assert_eq(world.terminators.is_terminator_consume("comma"), false)
		end)
	end)
	helpers.it("puts the consumption back after a restore that cannot be saved", function()
		World.run(function(world)
			world.terminators.set_terminators_consume({ period = true })
			world.answers.persist_terminators = false
		end, function(world)
			at(rows_of(world), "common.restore_recommended").fn()
			helpers.assert_eq(world.terminators.is_terminator_consume("period"), true)
		end)
	end)
end)

return helpers
