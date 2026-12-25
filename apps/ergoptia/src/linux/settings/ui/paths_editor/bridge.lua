--- settings/ui/paths_editor/bridge.lua

--- ==============================================================================
--- BRIDGE HANDLER: Paths / Config Editor
--- DESCRIPTION:
--- Implements the exact protocol emitted by _shared/ui/paths_editor/script.js.
--- Bridge name: "hsPaths".
--- ==============================================================================

local M = {}
M.bridge_name = "hsPaths"

local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")
local ConfigDirPicker = require("settings.ui.dir_picker")
local Version = require("updater.engine.version")
local LOG = "bridge.hsPaths"
local APP_NAME = "paths_editor"
local _save_owner = nil

local function dependency(state, field, module_name)
	if type(state[field]) == "table" then return state[field] end
	local ok, module = pcall(require, module_name)
	return ok and type(module) == "table" and module or nil
end

local function push(state, function_name, payload)
	local manager = dependency(state, "webview_manager", "core.ui.ui.webview_manager")
	if not manager or type(manager.eval_js) ~= "function" then return false end
	local ok, encoded = pcall(Json.encode, payload)
	if not ok or type(encoded) ~= "string" then
		Logger.error(LOG, "Could not encode the %s paths-editor payload.", function_name)
		return false
	end
	local pushed, accepted = pcall(manager.eval_js, APP_NAME,
		"if(window." .. function_name .. ") window." .. function_name .. "(" .. encoded .. ")")
	return pushed and accepted == true
end

--- Hands a picked folder back to the field it was picked for.
--- @param state table Daemon state and optional test-injected authorities.
--- @param path string The picked folder.
--- @param target string "logs" or "config".
--- @return boolean pushed
local function push_browse_result(state, path, target)
	local manager = dependency(state, "webview_manager", "core.ui.ui.webview_manager")
	if not manager or type(manager.eval_js) ~= "function" then return false end
	local ok_path, encoded_path = pcall(Json.encode, path)
	local ok_target, encoded_target = pcall(Json.encode, target)
	if not ok_path or not ok_target then
		Logger.error(LOG, "Could not encode the picked folder for the paths editor.")
		return false
	end
	local pushed, accepted = pcall(manager.eval_js, APP_NAME,
		"if(window.applyBrowseResult) window.applyBrowseResult(" .. encoded_path .. "," .. encoded_target .. ")")
	return pushed and accepted == true
end

local function build_strings(i18n)
	local keys = {
		"menu.paths.window_title",
		"paths_editor.heading", "paths_editor.subtitle", "paths_editor.label_config_dir",
		"paths_editor.label_logs_dir", "paths_editor.hint_logs_dir",
		"paths_editor.tag_default", "paths_editor.default_label", "paths_editor.tag_modified",
		"paths_editor.btn_browse", "paths_editor.btn_reset",
		"paths_editor.btn_cancel", "paths_editor.btn_save",
	}
	local strings = {}
	for _, key in ipairs(keys) do
		strings[key] = type(i18n) == "table" and type(i18n.get) == "function"
			and i18n.get(key) or key
	end
	return strings
end

--- Builds the exact payload consumed by window.initData().
--- @param state table Daemon state and optional test-injected authorities.
--- @return table|nil payload
local function build_initial_payload(state)
	local config_paths = dependency(state, "config_paths", "settings.engine.paths")
	if not config_paths or type(config_paths.get_config_dir) ~= "function"
		or type(config_paths.default_config_dir) ~= "function"
		or type(config_paths.get_logs_dir) ~= "function"
		or type(config_paths.default_logs_dir) ~= "function" then
		return nil
	end
	return {
		configDir = config_paths.get_config_dir(),
		defaultConfigDir = config_paths.default_config_dir(),
		logsDir = config_paths.get_logs_dir(),
		defaultLogsDir = config_paths.default_logs_dir(),
		version = state._version or Version.VERSION,
		strings = build_strings(dependency(state, "i18n", "core.i18n.engine.i18n")),
	}
end

local function hide(state, context)
	if type(context) == "table" and type(context.close_owned_window) == "function" then
		return context.close_owned_window() == true
	end
	local manager = dependency(state, "webview_manager", "core.ui.ui.webview_manager")
	if not manager or type(manager.hide) ~= "function" then return false end
	local ok, hidden = pcall(manager.hide, APP_NAME)
	return ok and hidden ~= false
end

--- Handles an incoming JS message.
--- @param payload any Action table from host_bridge.js.
--- @param state table Daemon state and optional test-injected authorities.
--- @return table|nil Diagnostic response; page data is pushed through eval_js.
function M.on_message(payload, state, context)
	state = type(state) == "table" and state or {}
	if type(payload) ~= "table" then return nil end
	local action = payload.action
	local manager = dependency(state, "webview_manager", "core.ui.ui.webview_manager")
	local epoch = type(context) == "table" and context.epoch or nil
	local current_epoch = manager and manager.current_epoch
	local native_current = manager and manager.page_current
	local function page_current()
		if epoch == nil then return true end
		if context.app_name ~= APP_NAME or type(current_epoch) ~= "function"
			or dependency(state, "webview_manager", "core.ui.ui.webview_manager") ~= manager
			or manager.current_epoch ~= current_epoch then return false end
		local ok, observed = pcall(current_epoch, APP_NAME)
		if not ok or observed ~= epoch or manager.current_epoch ~= current_epoch
			or dependency(state, "webview_manager", "core.ui.ui.webview_manager") ~= manager then return false end
		if action == "ready" or action == "cancel" then return true end
		if type(native_current) ~= "function" or manager.page_current ~= native_current then return false end
		local checked, live = pcall(native_current, APP_NAME, epoch)
		if not checked or live ~= true or manager.current_epoch ~= current_epoch
			or manager.page_current ~= native_current then return false end
		local reread, final = pcall(current_epoch, APP_NAME)
		return reread and final == epoch and dependency(state, "webview_manager", "core.ui.ui.webview_manager") == manager
			and manager.current_epoch == current_epoch
			and manager.page_current == native_current
	end
	if not page_current() then return nil end
	if action == "ready" then
		local data = build_initial_payload(state)
		if not data or not page_current() then return { pushed = false } end
		return { pushed = push(state, "initData", data), data = data }
	elseif action == "browse" then
		local config_paths = dependency(state, "config_paths", "settings.engine.paths")
		-- "logs" picks the logs folder; anything else the configuration folder.
		local target = payload.target == "logs" and "logs" or "config"
		local current = payload.current
		if current == nil and config_paths then
			local getter = target == "logs" and config_paths.get_logs_dir or config_paths.get_config_dir
			if type(getter) == "function" then current = getter() end
		end
		local selected, select_err = ConfigDirPicker.pick(
			dependency(state, "shell", "core.process.adapters.shell_runner"),
			config_paths,
			dependency(state, "i18n", "core.i18n.engine.i18n"),
			current
		)
		if not page_current() then return { picked = false } end
		if not selected then
			Logger.debug(LOG, "Folder picker returned no directory: %s.", tostring(select_err))
			return { picked = false }
		end
		return {
			picked = true,
			path = selected,
			pushed = push_browse_result(state, selected, target),
		}
	elseif action == "save" then
		if _save_owner then return { saved = false, busy = true } end
		local owner = { manager = manager, epoch = epoch }
		_save_owner = owner
		local function save_paths()
			local config_paths = dependency(state, "config_paths", "settings.engine.paths")
			-- A page that sends no logs folder keeps the stored one. A folder it
			-- does send is validated before anything is stored: refusing it after
			-- the configuration folder was saved reported a failed save that had
			-- half happened.
			local logs_dir = nil
			if type(payload.logsDir) == "string" then
				if not config_paths or type(config_paths.normalize_logs_dir) ~= "function"
					or type(config_paths.set_paths) ~= "function" then
					Logger.error(LOG, "The logs folder cannot be saved without its writer; editor remains open.")
					return { saved = false }
				end
				local normalized, refusal = config_paths.normalize_logs_dir(payload.logsDir)
				-- A folder the next start could not use is refused now rather than
				-- stored: install() would fall back to stdout for it.
				if normalized ~= nil and normalized ~= "" and normalized ~= config_paths.default_logs_dir() then
					local sink = dependency(state, "logger_sink", "core.logger.engine.sink")
					if not sink or type(sink.prepare_dir) ~= "function" then
						normalized, refusal = nil, "the logs folder cannot be prepared"
					else
						local ready, why = sink.prepare_dir(normalized)
						if ready ~= true then normalized, refusal = nil, why end
					end
				end
				if normalized == nil then
					Logger.error(LOG, "Logs folder '%s' was refused (%s); nothing was saved and the editor remains open.",
						payload.logsDir, tostring(refusal))
					return { saved = false }
				end
				logs_dir = payload.logsDir
			end
			if not page_current() then return { saved = false } end
			local saved = config_paths and type(config_paths.set_paths) == "function"
				and config_paths.set_paths(payload.configDir, logs_dir) == true
			if not saved then
	        Logger.error(LOG, "Configuration directory was not persisted; editor remains open.")
				return { saved = false }
			end
			if logs_dir ~= nil then
				-- The daemon outlives this editor's reload, so the running sink is
				-- moved now; until it is, every opener names the folder it writes.
				local sink = dependency(state, "logger_sink", "core.logger.engine.sink")
				local moved, move_err = false, "the logger sink cannot be moved"
				if sink and type(sink.repoint) == "function" then moved, move_err = sink.repoint() end
				if moved ~= true then
					Logger.error(LOG, "Logs folder saved, but the logger could not move there (%s); editor remains open.",
						tostring(move_err))
					return { saved = false }
				end
				Logger.info(LOG, "Logs now written to %s.", config_paths.get_logs_dir())
			end
			local reloaded = false
			if type(state.on_reload) == "function" then
				local ok, accepted = pcall(state.on_reload)
				reloaded = ok and accepted == true
				if not reloaded then Logger.error(LOG, "Configuration reload was refused after save.") end
			else
				Logger.warn(LOG, "Configuration directory saved; daemon reload is unavailable.")
			end
			if not reloaded then
				-- No restart follows to check the new folder at its start.
				local volume = dependency(state, "folder_volume", "settings.engine.folder_volume")
				if volume then
					volume.check(config_paths.get_config_dir(),
						{ notifier = dependency(state, "notifier", "platform.focus.application_notifier") })
				end
			end
			local hidden = false
			if reloaded and page_current() then
				hidden = hide(state, context)
				Logger.success(LOG, "Configuration directory persisted: %s", config_paths.get_config_dir())
			end
			return { saved = true, hidden = hidden, reloaded = reloaded }
		end
		local ok, result = pcall(save_paths)
		-- Only this branch sets the owner, and it refuses a second save meanwhile.
		_save_owner = nil
		if not ok then error(result, 0) end
		return result
	elseif action == "cancel" then
		if _save_owner and _save_owner.manager == manager and _save_owner.epoch == epoch then
			return { cancelled = false, hidden = false, busy = true }
		end
		return { cancelled = true, hidden = hide(state, context) }
	end

	Logger.debug(LOG, "Unknown action: %s", tostring(action))
	return nil
end

M._build_initial_payload = build_initial_payload

return M
