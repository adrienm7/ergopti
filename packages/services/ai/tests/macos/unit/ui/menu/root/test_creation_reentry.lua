--- tests/unit/ai/ui/menu/root/test_creation_reentry.lua

--- ==============================================================================
--- MODULE: AI Menu Creation Reentry
--- DESCRIPTION:
--- One menu is created at a time: a creation inside another one is refused, a
--- creation that raises frees the next one, and a refusal keeps the manager of
--- the last menu that was committed.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")





-- =================================
-- =================================
-- ======= 1/ Reentrant Menu =======
-- =================================
-- =================================

helpers.describe("AI menu creation: one at a time", function()
	helpers.it("refuses a menu created inside another one's creation", function()
		local nested
		with_root({ prepare = function(world)
			world.answers["models.new"] = function()
				nested = nested or world.menu.create(world.deps)
				return world.models
			end
		end }, function(world)
			helpers.assert_eq(nested, {})
			helpers.assert_eq(world.logged("warn"),
				{ "LLM menu creation refused inside an active startup identity boundary." })
			helpers.assert_type(world.handler.build_item, "function")
			helpers.assert_eq(world.count("engine.set_backend"), 1)
			helpers.assert_type(world.create().build_item, "function", "the boundary is open again")
		end)
	end)

	helpers.it("contains a creation that raises and opens the boundary again", function()
		with_root({ answers = { ["settings.new"] = function() error("settings broke", 0) end } }, function(world)
			helpers.assert_eq(world.handler, {})
			helpers.assert_eq(world.logged("error"),
				{ "LLM menu creation failed inside its identity boundary: settings broke <traceback>" })
			world.answers["settings.new"] = nil
			helpers.assert_type(world.create().build_item, "function")
			helpers.assert_eq(world.logged("warn"), {})
		end)
	end)

	helpers.it("keeps the last committed models manager after a refusal", function()
		with_root({}, function(world)
			local first = world.models
			world.answers["models.new"] = function() return setmetatable({}, { __index = first }) end
			world.answers["profiles.new"] = false
			helpers.assert_eq(world.create(), {})
			helpers.assert_true(world.menu.active_models_manager() == first)
		end)
	end)
end)
