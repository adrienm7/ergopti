--- _shared/tests/lua/menu/picker_sections_contract.lua

--- ==============================================================================
--- MODULE: Action Picker Sections Contract
--- DESCRIPTION:
--- The action picker's « Workflows » and « Tray menu » sections
--- (shortcuts.engine.actions.picker_sections): each workflow binds run_workflow
--- with its id, « New workflow… » closes the Workflows section, the tray rows
--- keep the menu's order and headings, a switch row lists its three modes
--- « label : mode », a greyed row stays listed with its reason, and a picker that
--- does not offer an action lists no section for it. Registered by both Lua
--- drivers; the AutoHotkey host builds the same items.
--- ==============================================================================

local M = {}

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Sections = require("shortcuts.engine.actions.picker_sections")

	local function translate(key)
		if key == "common.label_value" then return "{1}: {2}" end
		return "<" .. key .. ">"
	end
	local NODES = {
		{ label = "Debug", children = {
			{ label = "Open logs", value = "debug_menu/open_logs", type = "command" },
			{ label = "Detailed log", value = "debug_menu/detailed_log", type = "check" },
			{ label = "Field report", value = "debug_menu/field_report", type = "command", disabled = true,
				hint = "Logging is off." },
		} },
	}

	local function describe_items(items)
		local out = {}
		for _, item in ipairs(items) do
			if item.type == "heading" then out[#out + 1] = item.level .. ":" .. item.text
			elseif item.type == "preset" then
				out[#out + 1] = item.action .. "=" .. item.value .. (item.disabled and "!" or "")
			else out[#out + 1] = item.type .. ":" .. (item.label or item.id) end
		end
		return table.concat(out, " | ")
	end

	helpers.describe("action picker sections (shared contract)", function()
		helpers.it("lists the workflows, New workflow… and the tray rows as presets (picker-sections)", function()
			local catalogue = { { type = "action", id = "run_workflow", label = "Run a workflow" },
				{ type = "action", id = "menu_command", label = "Run a menu command" } }
			local items = Sections.append(catalogue, {
				translate = translate,
				workflows = function() return { { value = "wf_1", label = "Mine" } } end,
				menu_nodes = function() return NODES end,
			})
			helpers.assert_eq(#catalogue, 2, "the catalogue's own items are left as they were")
			helpers.assert_eq(describe_items(items), table.concat({
				"action:Run a workflow", "action:Run a menu command",
				"1:<dialog.action_picker.workflows_section>", "run_workflow=wf_1",
				"new_workflow:<dialog.action_picker.new_workflow>",
				"1:<dialog.action_picker.menu_section>", "2:Debug", "menu_command=debug_menu/open_logs",
				"menu_command=debug_menu/detailed_log:on", "menu_command=debug_menu/detailed_log:off",
				"menu_command=debug_menu/detailed_log:toggle", "menu_command=debug_menu/field_report!",
			}, " | "))
			helpers.assert_eq(items[#items].hint, "Logging is off.", "a greyed row names the reason its tray shows")
			helpers.assert_eq(items[10].label, "Detailed log: <menu_command.mode.off>",
				"a mode reads « label : mode » in the user's words")
		end)

		helpers.it("lists no section for an action the picker does not offer (picker-sections)", function()
			local asked = false
			local items = Sections.append({ { type = "action", id = "run_workflow", label = "W", disabled = true } }, {
				translate = translate,
				workflows = function() asked = true; return {} end,
				menu_nodes = function() asked = true; return NODES end,
			})
			helpers.assert_eq(#items, 1, "a greyed or absent action brings no section")
			helpers.assert_true(not asked, "nor reads its source")
			items = Sections.append({ { type = "action", id = "run_workflow", label = "W" } }, {
				translate = translate,
				workflows = function() return nil end,
				menu_nodes = function() return {} end,
			})
			helpers.assert_eq(describe_items(items), "action:W | 1:<dialog.action_picker.workflows_section> | "
				.. "new_workflow:<dialog.action_picker.new_workflow>", "an unreadable file still offers a new workflow")
		end)
	end)
end

return M
