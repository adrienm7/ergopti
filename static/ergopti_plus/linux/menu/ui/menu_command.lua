--- menu/ui/menu_command.lua

--- ==============================================================================
--- MODULE: Menu Command (Linux)
--- DESCRIPTION:
--- Runs one row of the tray menu named by its reference (the menu_command
--- action of a binding, or the menu_command step of a workflow) through the
--- row the tray published, by the shared rule of menu/engine/menu_item_ref.lua.
---
--- FEATURES & RATIONALE:
--- 1. The published tree comes from the current menu rebuild owner
---    (menu/ui/builder/rebuild_owner.lua), handed over by each owner: the row's own
---    action runs, behind the same hold as a click during a refresh.
--- 2. Without a tray (the daemon started without --tray) a reference is
---    refused with the « not shown » reason, never run some other way.
--- 3. A refusal is a warning notice naming the reason the tray shows.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "menu.ui.menu_command"

-- The published-tree reader of the current menu rebuild owner.
local _tree_source = nil

--- Sets where the published tray tree is read. Each tray owner the daemon
--- builds hands its reader over; a later owner (a rebuilt tray) takes over
--- from the earlier one, which is retired with its tree.
--- @param source function () -> rows|nil (rebuild_owner.published_tree).
function M.set_tree_source(source)
	assert(type(source) == "function", "the menu command needs a published-tree reader")
	if rawequal(_tree_source, source) then error("menu/ui/menu_command: this reader is already set", 2) end
	if _tree_source ~= nil then
		Logger.info(LOG, "A new tray owner takes over the published-tree reader.")
	else
		Logger.debug(LOG, "Published-tree reader set.")
	end
	_tree_source = source
end

--- The published tray tree, nil without a tray or while it cannot publish.
--- @return table|nil
function M.tree()
	return _tree_source and _tree_source() or nil
end

--- The tray rows a menu_command binding or workflow step can name, by menu
--- path in tray order, read from the published tray.
--- @param tree_source function|nil Replaces the published-tree reader (tests).
--- @return table rows { value, label, type, disabled } (menu_item_ref.flatten).
function M.rows(tree_source)
	local ManifestMenu = require("menu.engine.manifest_menu")
	local Ref = require("menu.engine.menu_item_ref")
	return Ref.flatten(Ref.picker_tree((tree_source or M.tree)(), ManifestMenu.row_ref, ManifestMenu.resolve_menu_ref))
end

--- Asks for a menu_command value: a row of the published tray, listed by its
--- menu path in tray order, then for a check, toggle or feature row whether
--- to turn it on, off or toggle it.
--- @param title string Window title.
--- @param prompt string The kind's prompt (plain text).
--- @param prior string|nil The stored reference.
--- @param deps table|nil { pick, tree } (tests).
--- @return string|nil value The reference; nil when cancelled.
function M.ask(title, prompt, prior, deps)
	deps = deps or {}
	local pick = deps.pick or require("core.ui.ui.choice_prompt").pick
	local Ref = require("menu.engine.menu_item_ref")
	local rows = M.rows(deps.tree)
	if #rows == 0 then
		Logger.warn(LOG, "No menu row to assign: the tray menu is not published.")
		return nil
	end
	local by_value, choices = {}, {}
	for _, row in ipairs(rows) do
		by_value[row.value] = row
		choices[#choices + 1] = { value = row.value, label = row.label }
	end
	local base = type(prior) == "string" and (prior:gsub(":%a+$", "")) or nil
	local picked = pick(title, prompt, choices, base)
	if picked == nil then return nil end
	if not Ref.SWITCH_TYPES[by_value[picked].type] then return picked end
	local I18n = require("core.i18n.engine.i18n")
	-- Dialog choices, not tray rows: the native-menu-rows census reads a row in
	-- any `label = i18n.get(...)` under menu/ui/, so the label is named first.
	local modes = {}
	for _, mode in ipairs({ "on", "off", "toggle" }) do
		local mode_label = I18n.get("menu_command.mode." .. mode)
		modes[#modes + 1] = { value = mode, label = mode_label }
	end
	local template = I18n.get("dialog.gestures.param_menu_mode")
	local at = template:find("{1}", 1, true)
	local question = at and template:sub(1, at - 1) .. by_value[picked].label .. template:sub(at + 3) or template
	local prior_mode = type(prior) == "string" and prior:match(":(%a+)$") or "toggle"
	local mode = pick(title, question, modes, prior_mode)
	if mode == nil then return nil end
	return picked .. ":" .. mode
end

--- Runs one menu item reference.
--- @param reference string « <menu_key>/<row> » with its mode or value.
--- @return boolean ran True when the row ran or already showed the asked state.
function M.run(reference)
	local ManifestMenu = require("menu.engine.manifest_menu")
	local i18n = require("core.i18n.engine.i18n")
	return require("menu.engine.menu_item_ref").execute(reference, {
		resolve = ManifestMenu.resolve_menu_ref,
		tag_of = ManifestMenu.row_ref,
		tree = M.tree,
		translate = i18n.get,
		notify = function(text)
			if require("platform.system.notifier").send(text, { level = "warning" }) ~= true then
				Logger.warn(LOG, "A menu command notice could not be shown.")
			end
		end,
		logger = Logger,
		log = LOG,
	})
end

return M
