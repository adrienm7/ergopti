--- tests/unit/ai/ui/menu/panels_small/test_temperature_panel.lua

--- ==============================================================================
--- MODULE: Temperature Panel Behaviour
--- DESCRIPTION:
--- Pins the rows the generation submenu receives and the auto-raise command the
--- shared child template delivers.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu.panels_small_fixture")

local COMMAND = "llm_auto_raise_temperature"

local function build(world, overrides)
	local out = { { label = "kept" } }
	local child = world.panel("temperature").build(world.ctx(overrides), out)
	-- The panel appends row data; the shared renderer draws it as the root does.
	return child, world.menu.render_rows(out, "temperature")
end

helpers.describe("temperature panel rows", function()
	helpers.it("appends the current value and its reset after the existing rows", function()
		Fixture.run(function(world)
			local _, rows = build(world)
			helpers.assert_eq(Fixture.titles(rows), { "kept", "temperature=0.7", "reset=0.1" })
			helpers.assert_eq(rows[2].disabled, nil)
			helpers.assert_eq(rows[3].disabled, nil)
			rows[2].fn()
			helpers.assert_eq(world.settings.calls, { "set_temperature" })
			rows[3].fn()
			helpers.assert_eq(world.settings.calls, { "set_temperature", "reset_temperature" })
			helpers.assert_eq(world.log, {})
		end)
	end)

	helpers.it("offers no reset at the default and greys the rows while disabled", function()
		Fixture.run(function(world)
			world.state.llm_temperature = 0.1
			local _, rows = build(world, { is_disabled = true })
			helpers.assert_eq(Fixture.titles(rows), { "kept", "temperature=0.1" })
			helpers.assert_eq(rows[2].disabled, true)
		end)
	end)

	helpers.it("appends nothing and returns nil when the shared template is refused", function()
		Fixture.run(function(world)
			package.loaded["menu.engine.manifest_menu"] = { template_rows = function() return nil end }
			local child, rows = build(world)
			helpers.assert_eq(child, nil)
			helpers.assert_eq(Fixture.titles(rows), { "kept" })
		end)
	end)
end)

helpers.describe("temperature panel auto-raise", function()
	helpers.it("toggles through the settings owner for two or more predictions", function()
		Fixture.run(function(world)
			world.state.llm_num_predictions = 2
			local child = build(world)
			helpers.assert_eq(child.state_getters.llm_auto_raise_ready(), true)
			helpers.assert_eq(child.state_getters.llm_auto_raise_enabled(), false)
			helpers.assert_eq(child.commands[COMMAND](), "committed")
			helpers.assert_eq(world.transactions, { {
				key = "llm_auto_raise_temp", value = true,
				runtime_fn = "set_llm_auto_raise_temp", publish_setting = false,
			} })
			world.state.llm_auto_raise_temp = true
			helpers.assert_eq(child.state_getters.llm_auto_raise_enabled(), true)
			child.commands[COMMAND]()
			helpers.assert_eq(world.transactions[2].value, false)
		end)
	end)

	helpers.it("refuses a single prediction, read at click time", function()
		Fixture.run(function(world)
			local child = build(world)
			world.state.llm_num_predictions = 1
			helpers.assert_eq(child.state_getters.llm_auto_raise_ready(), false)
			helpers.assert_eq(child.commands[COMMAND](), false)
			helpers.assert_eq(world.transactions, {})
		end)
	end)

	helpers.it("refuses a disabled menu even with many predictions", function()
		Fixture.run(function(world)
			local child = build(world, { is_disabled = true })
			helpers.assert_eq(child.state_getters.llm_auto_raise_ready(), false)
			helpers.assert_eq(child.commands[COMMAND](), false)
			helpers.assert_eq(world.transactions, {})
		end)
	end)

	helpers.it("reads a textual count, and the default when the count is unusable", function()
		Fixture.run(function(world)
			local child = build(world)
			local ready = child.state_getters.llm_auto_raise_ready
			world.state.llm_num_predictions = "1"
			helpers.assert_eq(ready(), false)
			world.state.llm_num_predictions = "2"
			helpers.assert_eq(ready(), true)
			world.state.llm_num_predictions = "many"
			helpers.assert_eq(ready(), true)
			world.defaults.llm_num_predictions = 1
			helpers.assert_eq(ready(), false)
		end)
	end)
end)
