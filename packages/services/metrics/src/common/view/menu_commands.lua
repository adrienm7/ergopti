--- common/metrics/engine/view/menu_commands.lua

--- ==============================================================================
--- MODULE: Metrics Menu Commands
--- DESCRIPTION:
--- The one map from the metrics submenu's command ids
--- (settings.engine.keys COMMAND) to what each does, shared by the macOS and
--- Linux menus. A driver injects only its platform ports, grouped by the thing
--- they drive (collection, scope, encryption, filters, windows, desktop widgets, WPM widget,
--- WPM readout); this module wires every command id to its port.
---
--- FEATURES & RATIONALE:
--- 1. One Wiring: which port answers which command is written here once, so
---    the two Lua drivers cannot route the same row to different behaviour.
--- 2. Fail Fast: a missing group, a missing port function or an unknown group
---    raises when the menu is built, never as a dead row at the first click.
--- 3. Pass-Through: a command is the driver's port function itself, so its
---    arguments and its return value reach the renderer unchanged.
--- ==============================================================================

local M = {}

local COMMAND = require("settings.engine.keys").COMMAND

--- The port groups a driver supplies, and the functions each group holds.
M.PORTS = {
	collection = { "toggle" },
	scope = { "restore" },
	vault = { "show_code", "transfer", "import", "backup" },
	filters = { "private", "secure", "sysauth" },
	windows = { "typing", "apps", "widgets" },
	widgets = { "toggle" },
	wpm_widget = { "toggle", "toggle_colors", "toggle_graph", "reset_position", "toggle_editing" },
	wpm_readout = { "toggle", "toggle_colors" },
}

--- Every command id this module wires, with the port that answers it.
M.WIRING = {
	{ id = COMMAND.METRICS_TOGGLE, group = "collection", port = "toggle" },
	{ id = COMMAND.SCOPE_RESTORE, group = "scope", port = "restore" },
	{ id = COMMAND.VAULT_SHOW_CODE, group = "vault", port = "show_code" },
	{ id = COMMAND.VAULT_TRANSFER, group = "vault", port = "transfer" },
	{ id = COMMAND.VAULT_IMPORT, group = "vault", port = "import" },
	{ id = COMMAND.METRICS_BACKUP, group = "vault", port = "backup" },
	{ id = COMMAND.FILTER_PRIVATE, group = "filters", port = "private" },
	{ id = COMMAND.FILTER_SECURE, group = "filters", port = "secure" },
	{ id = COMMAND.FILTER_SYSAUTH, group = "filters", port = "sysauth" },
	{ id = COMMAND.SHOW_TYPING, group = "windows", port = "typing" },
	{ id = COMMAND.SHOW_APPS, group = "windows", port = "apps" },
	{ id = COMMAND.DESKTOP_WIDGETS_OPEN, group = "windows", port = "widgets" },
	{ id = COMMAND.DESKTOP_WIDGETS_SHOWN, group = "widgets", port = "toggle" },
	{ id = COMMAND.WPM_WIDGET, group = "wpm_widget", port = "toggle" },
	{ id = COMMAND.WIDGET_COLORS, group = "wpm_widget", port = "toggle_colors" },
	{ id = COMMAND.INCLUDE_REALTIME, group = "wpm_widget", port = "toggle_graph" },
	{ id = COMMAND.RESET_WPM_POSITION, group = "wpm_widget", port = "reset_position" },
	{ id = COMMAND.EDIT_WPM_WIDGET, group = "wpm_widget", port = "toggle_editing" },
	{ id = COMMAND.WPM_MENUBAR, group = "wpm_readout", port = "toggle" },
	{ id = COMMAND.MENUBAR_COLORS, group = "wpm_readout", port = "toggle_colors" },
}

--- Builds the metrics submenu's command table from a driver's ports.
--- @param ports table One table per M.PORTS group, each holding its functions.
--- @return table commands Command id -> the driver's port function.
function M.build(ports)
	if type(ports) ~= "table" then error("metrics menu commands need the driver's ports", 2) end
	for group in pairs(ports) do
		if M.PORTS[group] == nil then error("metrics menu commands: unknown port group " .. tostring(group), 2) end
	end
	for group, names in pairs(M.PORTS) do
		local supplied = ports[group]
		if type(supplied) ~= "table" then error("metrics menu commands: missing port group " .. group, 2) end
		local known = {}
		for _, name in ipairs(names) do
			known[name] = true
			if type(supplied[name]) ~= "function" then
				error("metrics menu commands: port " .. group .. "." .. name .. " is not a function", 2)
			end
		end
		for name in pairs(supplied) do
			if not known[name] then
				error("metrics menu commands: unknown port " .. group .. "." .. tostring(name), 2)
			end
		end
	end
	local commands = {}
	for _, wire in ipairs(M.WIRING) do commands[wire.id] = ports[wire.group][wire.port] end
	return commands
end

return M
