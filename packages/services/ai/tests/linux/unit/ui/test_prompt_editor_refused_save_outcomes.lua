--- tests/unit/ai/ui/test_prompt_editor_refused_save_outcomes.lua

--- ==============================================================================
--- MODULE: Prompt Editor Refused Save Outcomes
--- DESCRIPTION:
--- Drives ai/ui/prompt_editor/bridge.lua through a save its owner refuses while
--- the editor is replaced, canceled or answered without a state: the failure is
--- told only to the editor whose draft is still open. An editor that could not
--- open leaves none behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.prompt_editor_world")

--- Opens an editor whose owner refuses the save, then runs body.
local function refusing(body)
	World.with_editor(function(world, bridge)
		local _, _, owner = World.open(world)
		local _, data = World.ready(world)
		owner.accept = false
		body(world, bridge, data, owner)
	end)
end

helpers.describe("prompt editor bridge: a refused save", function()
	helpers.it("asks nothing about the page of an editor the save replaced", function()
		refusing(function(world, bridge, data, owner)
			owner.hook = function() bridge.open(nil, function() return true end) end
			helpers.assert_eq(bridge.on_message(World.saving(data), world.state), { saved = false, closed = false })
			helpers.assert_nil(world.live_asked)
			helpers.assert_eq(world.notices, {})
			helpers.assert_eq(bridge.is_open(), true)
		end)
	end)

	helpers.it("answers the page of a daemon that handed no state", function()
		refusing(function(world, bridge, data)
			helpers.assert_eq(bridge.on_message(World.saving(data), nil), { saved = false, closed = false })
			helpers.assert_eq(world.notices, {})
			helpers.assert_eq(bridge.is_open(), true)
		end)
	end)

	helpers.it("tells nothing to an editor canceled meanwhile, though its window stayed", function()
		refusing(function(world, bridge, data)
			local canceled
			world.hide_ok = false
			world.on_live = function() canceled = bridge.on_message(World.message(data, "cancel"), world.state) end
			helpers.assert_eq(bridge.on_message(World.saving(data), world.state).saved, false)
			helpers.assert_eq(canceled, { cancelled = true, closed = false })
			helpers.assert_eq(world.notices, {})
		end)
	end)
end)

helpers.describe("prompt editor bridge: an editor that did not open", function()
	helpers.it("leaves none open when the next one cannot be named", function()
		World.with_editor(function(world, bridge)
			World.open(world)
			package.loaded["core.i18n.engine.i18n"].get = function() error("no catalogue") end
			helpers.assert_eq(pcall(World.open, world), false)
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)

	helpers.it("leaves none open when the window is refused, nor after a reset", function()
		World.with_editor(function(world, bridge)
			world.show_ok = false
			helpers.assert_eq((World.open(world)), false)
			helpers.assert_eq(bridge.is_open(), false)
			world.show_ok = true
			World.open(world)
			helpers.assert_eq(bridge.is_open(), true)
			bridge._reset()
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)
end)
