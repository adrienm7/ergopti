--- tests/unit/ai/ui/menu/triggers/test_requirement_begin_reentry.lua

--- ==============================================================================
--- MODULE: Requirement Begin Re-entry Regression
--- DESCRIPTION:
--- A settlement observer may start its owner's next requirement while that owner's
--- own request is still retrying the cleanup that releases the observed operation.
--- Both requests must be accepted; the traversal once raised on the growing table.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.ai.ui.trigger_ports_fixture")

helpers.describe("requirement registry begin", function()
	helpers.it("accepts a request begun by an observer of the retried cleanup", function()
		helpers.with_fresh_modules({
			"core.logger.engine.logger", "ai.ui.menu.requirement_operation_registry",
		}, function()
			package.loaded["core.logger.engine.logger"] = Ports.recording_logger("menu_llm.requirements")
			local Registry = require("ai.ui.menu.requirement_operation_registry")
			-- Several table sizes: whether a growing traversal raises depends on the layout.
			for size = 1, 40 do
				local registry = Registry.new({ backend = "mlx" })
				local owner = registry.create_owner("switch")
				local others = {}
				for index = 1, size do others[index] = registry.begin(registry.create_owner("other")) end
				local joined = false
				local debt = registry.begin(owner)
				debt.lifecycle.adopt({}, function() return joined end)
				debt.finish(nil, "done")
				local nested
				registry.when_settled(owner, function() nested = registry.begin(owner) end)
				joined = true
				local operation, reason = registry.begin(owner)
				helpers.assert_eq(reason, nil, "size " .. size)
				helpers.assert_eq(operation.is_authorized(), true, "size " .. size)
				helpers.assert_eq(nested.is_authorized(), true, "size " .. size)
			end
		end)
	end)
end)
