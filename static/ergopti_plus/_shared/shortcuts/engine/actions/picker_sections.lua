--- _shared/shortcuts/engine/actions/picker_sections.lua

--- ==============================================================================
--- MODULE: Action Picker Sections
--- DESCRIPTION:
--- The two sections the action picker shows after the catalogue: « Workflows »,
--- every workflow the user created (binding run_workflow with its id) and
--- « New workflow… », and « Tray menu », the rows of the published tray as a
--- tree mirroring it (binding menu_command with the row's reference).
---
--- FEATURES & RATIONALE:
--- 1. Presets, not new actions: a preset row confirms its action with its value
---    through the picker's ordinary confirm, so each host stores it the way it
---    stores a value the page's own editor collected, after its validation.
--- 2. A section appears only when the picker offers its action (run_workflow,
---    menu_command) enabled: a binding kind that cannot run it lists neither.
--- 3. A check, toggle or feature row lists its three modes, « label : mode »,
---    so the mode chooser is part of the tree the keyboard and the search
---    already walk. Not a heading over them: the rows after it would read as
---    its own, the picker folding every entry under the heading above it.
--- 4. A greyed tray row stays listed, greyed, with its reason as its hint.
--- 5. Pure Lua: macOS and Linux pass their workflow choices and tray tree; the
---    AutoHotkey host builds the same items (shortcuts/ui/action_picker_webview.ahk).
--- ==============================================================================

local LabelValue = require("core.i18n.engine.label_value")

local M = {}

--- The switch modes, in the order the picker lists them.
M.MODES = { "on", "off", "toggle" }

--- Row types that take a switch mode (menu/engine/menu_item_ref.lua).
local SWITCH_TYPES = { check = true, toggle = true, feature = true }

--- Appends the tray tree's rows as picker items.
--- @param out table Picker items, appended in place.
--- @param nodes table menu_item_ref.picker_tree nodes.
--- @param level number Heading level of this depth.
--- @param translate function key -> string.
local function append_menu(out, nodes, level, translate)
	for _, node in ipairs(nodes) do
		if node.children then
			out[#out + 1] = { type = "heading", level = level, text = node.label }
			append_menu(out, node.children, level + 1, translate)
		elseif SWITCH_TYPES[node.type] then
			for _, mode in ipairs(M.MODES) do
				out[#out + 1] = { type = "preset", action = "menu_command", value = node.value .. ":" .. mode,
					label = LabelValue.compose(translate, node.label, translate("menu_command.mode." .. mode)),
					disabled = node.disabled == true, hint = node.hint }
			end
		else
			out[#out + 1] = { type = "preset", action = "menu_command", value = node.value, label = node.label,
				disabled = node.disabled == true, hint = node.hint }
		end
	end
end

--- The picker items with the Workflows and Tray menu sections appended.
--- @param items table The catalogue's picker items ({ type = "heading" | "action", … }).
--- @param ports table {
---   translate = function(key) -> string,
---   workflows = function() -> array of { value = id, label = name } | nil (an unreadable file),
---   menu_nodes = function() -> menu_item_ref.picker_tree nodes }
--- @return table items A new array; `items` is left as it was.
function M.append(items, ports)
	local out, offered = {}, {}
	for index, item in ipairs(items) do
		out[index] = item
		if item.type == "action" and item.disabled ~= true then offered[item.id] = true end
	end
	if offered.run_workflow then
		out[#out + 1] = { type = "heading", level = 1, text = ports.translate("dialog.action_picker.workflows_section") }
		for _, choice in ipairs(ports.workflows() or {}) do
			out[#out + 1] = { type = "preset", action = "run_workflow", value = choice.value, label = choice.label }
		end
		out[#out + 1] = { type = "new_workflow", label = ports.translate("dialog.action_picker.new_workflow") }
	end
	if offered.menu_command then
		local nodes = ports.menu_nodes()
		if #nodes > 0 then
			out[#out + 1] = { type = "heading", level = 1, text = ports.translate("dialog.action_picker.menu_section") }
			append_menu(out, nodes, 2, ports.translate)
		end
	end
	return out
end

return M
