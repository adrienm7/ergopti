--- shortcuts/ui/user_workflows_bridge.lua

--- ==============================================================================
--- BRIDGE HANDLER: User Workflows Editor (Linux)
--- DESCRIPTION:
--- Hosts _shared/ui/user_workflows (bridge "hsWorkflows") on WebKitGTK: the
--- messages go to the shared editor host
--- (_shared/shortcuts/engine/workflows/editor_host.lua) with the Linux ports:
--- the page push through the webview manager, the native file dialogs for an
--- import and an export, and the runnable actions of the gesture catalogue for
--- the « Ergopti action » step, whose value the prompt of a binding asks.
---
--- FEATURES & RATIONALE:
--- 1. One host per open page: a message of a page the manager no longer shows
---    (an older epoch) is ignored, so a closed window never saves.
--- 2. A closed window stops its test run and drops the binding that waited for
---    a new workflow: one created later, for another reason, is not bound.
--- 3. The dialogs run through ui/modal like every tray dialog, which hands the
---    grabbed keyboard back to the desktop while they are open.
--- ==============================================================================

local M = {}
M.bridge_name = "hsWorkflows"

local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")

local LOG = "bridge.hsWorkflows"
local EditorHost = require("shortcuts.engine.workflows.editor_host")
local APP_NAME = EditorHost.APP_ID

local _host = nil
-- The binding waiting for the workflow the user creates (the action picker's
-- « New workflow… »): kept across the page's reloads until a save adds one or
-- the window closes.
local _on_created = nil

--- Arms a host to hand the next created workflow to the waiting binding.
--- @param host table The editor host.
local function arm_creation(host)
	if not _on_created then return end
	host.watch_creation(function(id)
		local callback = _on_created
		_on_created = nil
		if callback then callback(id) end
	end)
end

--- @param state table
--- @param field string
--- @param module_name string
--- @return table|nil The injected authority, else the module.
local function dependency(state, field, module_name)
	if type(state[field]) == "table" then return state[field] end
	local ok, module = pcall(require, module_name)
	return ok and type(module) == "table" and module or nil
end

--- The runnable action ids of the Linux catalogue.
--- @param state table
--- @return table
local function action_ids(state)
	local gestures = dependency(state, "gestures", "gestures.engine.manager")
	local ids = {}
	for _, id in ipairs(gestures.get_action_names()) do
		if gestures.is_runnable(id) then ids[#ids + 1] = id end
	end
	return ids
end

-- What each file dialog of the editor is titled, and the files it shows.
local DIALOGS = {
	export = { title = "workflows.editor.export", filter = "*.json", save = true },
	json = { title = "workflows.editor.import", filter = "*.json", save = false },
	png = { title = "workflows.editor.add_image", filter = "*.png", save = false },
}

--- Asks the user for a file to read or to write, starting in the home folder.
--- @param state table
--- @param dialog table One of DIALOGS.
--- @param default_name string|nil The name an export proposes.
--- @return string|nil path
local function pick_file(state, dialog, default_name)
	local folder = require("settings.engine.paths").home() .. "/"
	local chosen, why = require("apps.ui.chooser").pick_path(
		dependency(state, "shell", "core.process.adapters.shell_runner"),
		dependency(state, "i18n", "core.i18n.engine.i18n").get(dialog.title),
		false, folder .. (default_name or ""), state.modal, dialog)
	if not chosen then Logger.info(LOG, "No workflow file chosen: %s.", tostring(why)) end
	return chosen
end

--- The shared editor host with the Linux ports, built for the open page.
--- @param state table
--- @return table host
local function host_for(state)
	if _host then return _host end
	local manager = dependency(state, "webview_manager", "core.ui.ui.webview_manager")
	local i18n = dependency(state, "i18n", "core.i18n.engine.i18n")
	local FileSystem = dependency(state, "file_system", "core.fs.adapters.file_system")
	_host = EditorHost.new({
		workflows = dependency(state, "workflows", "shortcuts.engine.workflows"),
		push = function(function_name, payload)
			local ok, encoded = pcall(Json.encode, payload)
			if not ok then
				Logger.error(LOG, "Could not encode the %s workflow-editor payload.", function_name)
				return
			end
			manager.eval_js(APP_NAME, "if(window." .. function_name .. ") window." .. function_name .. "(" .. encoded .. ")")
		end,
		translate = function(key) return i18n.get(key) end,
		action_ids = function() return action_ids(state) end,
		parameter_kind = function(id)
			return dependency(state, "gestures", "gestures.engine.manager").get_action_parameter_spec(id)
		end,
		pick_parameter = function(id, value, done)
			require("shortcuts.ui.user_action_editor").ask_step(dependency(state, "gestures", "gestures.engine.manager"), id, value,
				require("menu.ui.builder.dialogs").show_error, done)
		end,
		menu_items = function() return require("menu.ui.command").rows() end,
		save_path = function(default_name) return pick_file(state, DIALOGS.export, default_name) end,
		open_path = function(kind) return pick_file(state, DIALOGS[kind == "png" and "png" or "json"]) end,
		read_file = function(path)
			local body, status = FileSystem.read_with_status(path)
			if status ~= "ok" then return nil end
			return body
		end,
		write_file = function(path, text) return FileSystem.write(path, text) == true end,
		close = function() manager.hide(APP_NAME) end,
	})
	arm_creation(_host)
	return _host
end

--- Handles an incoming message of the page.
--- @param payload any The page's message, as the JSON text it posts.
--- @param state table Daemon state and optional test-injected authorities.
--- @param context table|nil { app_name, epoch } from the manager.
function M.on_message(payload, state, context)
	state = type(state) == "table" and state or {}
	local message = EditorHost.message(payload)
	if message == nil then return nil end
	local manager = dependency(state, "webview_manager", "core.ui.ui.webview_manager")
	if type(context) == "table" and context.epoch ~= nil and type(manager.current_epoch) == "function" then
		local ok, observed = pcall(manager.current_epoch, APP_NAME)
		if not ok or observed ~= context.epoch then
			Logger.info(LOG, "A message of a closed workflow editor page was ignored.")
			return nil
		end
	end
	if message.action == "ready" then _host = nil end
	host_for(state).on_message(message)
	return nil
end

--- Opens the window (the Shortcuts menu row).
--- @param state table|nil Daemon state and optional test-injected authorities.
--- @param opts table|nil { on_created = function(id) }: the action picker's
---   « New workflow… », called once with the id of the workflow the next save
---   adds, to bind it where it was asked for.
--- @return boolean shown
function M.open(state, opts)
	local manager = dependency(state or {}, "webview_manager", "core.ui.ui.webview_manager")
	local shown = manager.show(APP_NAME)
	if shown == false then
		Logger.warn(LOG, "The workflow editor window could not be opened.")
		return false
	end
	-- Only a window that opened can create the workflow a binding waits for.
	if type(opts) == "table" and type(opts.on_created) == "function" then
		if _on_created then Logger.info(LOG, "A newer « New workflow » request replaces the waiting one.") end
		_on_created = opts.on_created
		if _host then arm_creation(_host) end
	end
	return true
end

--- Ends what the closed window left: its test run, its host and the binding
--- waiting for a workflow it no longer creates. The manager calls it for its own
--- page only, whichever way the window closed.
function M.on_window_closed()
	_host, _on_created = nil, nil
	require("shortcuts.engine.workflows").abort_all()
end

return M
