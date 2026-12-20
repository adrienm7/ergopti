--- tests/unit/menu/structure/test_picker_sections.lua

--- ==============================================================================
--- MODULE: Action Picker Sections
--- DESCRIPTION:
--- Replays the shared section contract on this driver, then builds the
--- picker's payload with this driver's sources: its workflow owner and the
--- tray's published tree.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.menu.picker_sections_contract").register(helpers)

helpers.describe("action picker sections in the Linux payload (picker-sections)", function()
	helpers.it("adds the user's workflows to a picker that offers run_workflow (picker-sections)", function()
		local saved = package.loaded["shortcuts.engine.workflows"]
		package.loaded["shortcuts.engine.workflows"] = { choices = function()
			return { { value = "wf_9", label = "Morning" } }
		end }
		local ok, err = pcall(function()
			local Bridge = helpers.load_module("shortcuts.ui.action_picker.bridge")
			local payload = Bridge.build_init_payload({ items = {
				{ type = "action", id = "run_workflow", label = "Run a workflow" } } })
			local found = false
			for _, item in ipairs(payload.items) do
				if item.type == "preset" and item.action == "run_workflow" and item.value == "wf_9" then found = true end
			end
			helpers.assert_true(found, "the workflow is a preset of run_workflow")
			helpers.assert_eq(payload.items[#payload.items].type, "new_workflow", "then « New workflow… »")
		end)
		package.loaded["shortcuts.engine.workflows"] = saved
		if not ok then error(err, 0) end
	end)
end)
