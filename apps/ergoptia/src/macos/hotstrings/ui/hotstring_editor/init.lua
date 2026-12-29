--- hotstrings/ui/hotstring_editor/init.lua

--- ==============================================================================
--- MODULE: Hotstring Editor UI
--- DESCRIPTION:
--- Provides a webview-based interface for users to create, edit, and manage
--- custom hotstrings. Handles the communication between the JS frontend and
--- the Lua backend (file I/O, config generation, and window management).
---
--- FEATURES & RATIONALE:
--- 1. Singleton Preservation: Pressing the shortcut multiple times preserves the currently open window (and any ongoing text input) by bringing it to the front, creating a new window only if it is completely closed.
--- 2. Space Teleportation & Focus: Leverages the UI builder to natively teleport the window to the active macOS space and grant it focus, while allowing other apps to overlap it when clicked.
--- 3. Centralized Creation: Window properties are managed via the ui_builder factory.
--- ==============================================================================

local M = {}
local WebviewResult = require("core.ui.adapters.webview_result")

local hs            = hs
local toml_reader   = require("core.text.engine.toml.reader")
local toml_writer   = require("core.text.engine.toml.writer")
local ReadableSource = require("hotstrings.engine.catalogue.readable_source")
local ui_builder    = require("core.ui.ui.builder")
local Logger        = require("core.logger.engine.logger")
local notifications = require("core.ui.engine.notifications")
local i18n          = require("core.i18n.engine.i18n")
local Paths         = require("core.fs.engine.paths")
local FileSystem    = require("core.fs.adapters.file_system")
local DeferredWork  = require("core.timing.engine.deferred_work")
local ActionEntry   = require("hotstrings.engine.matcher.action_entry")
local SaveValidation = require("hotstrings.ui.hotstring_editor.save_validation")
local EditorRequests = require("hotstrings.engine.catalogue.editor_requests")
local Clipboard     = require("clipboard.adapters.clipboard")
local FilePanel     = require("core.ui.adapters.file_panel")
local LOG           = "hotstring_editor"





-- ====================================
-- ====================================
-- ======= 1/ Constants & State =======
-- ====================================
-- ====================================

-- Fallback only. The live value comes from keymap.PERSONAL_GROUP_NAME, which is
-- the SAME name hotstrings/engine/catalogue/personal_hotstrings.lua uses to load this very file at boot.
-- Reloading it under a different group name did not replace the boot copy: the
-- dedup key includes the group, so both survived, and the sort comparator broke
-- the tie on group_order — a first-load-wins counter the boot group always wins.
-- The editor's freshly saved text therefore lost to the text it replaced.
local PERSONAL_GROUP_FALLBACK = "personal"

local STAR_CANONICAL    = "★"

-- A library larger than this is not a text expander's export.
local IMPORT_FILE_MAX_BYTES = 32 * 1024 * 1024

-- Absolute path to the assets folder. The hotstring-editor frontend (index.html,
-- script.js, style.css) lives in the cross-driver _shared/ui/ tree so the Windows
-- WebView2 host and this macOS host render the exact same UI; we resolve it
-- through Paths.shared (mirrors onboarding / model_browser).
local ASSETS_DIR = (Paths.shared("ui/hotstring_editor") or "") .. "/"

-- Global module state
local _toml_path       = nil
local _keymap          = nil
local _webview         = nil
local _usercontent     = nil
local _closing_webview = nil
local _owner          = nil

--- Tests delivery authority without discarding retained native cleanup debt.
--- @param owner table Captured editor session.
--- @return boolean current
local function owner_is_current(owner)
	if owner ~= nil and _owner == owner and not owner.retired then return true end
	if owner and not owner.discard_reported then
		owner.discard_reported = true
		Logger.debug(LOG, "Discarding retired hotstring editor callbacks.")
	end
	return false
end
local _is_focused      = false
local _pending_mode    = "menu"
-- What the hotstring palette asked the next opening to show, or nil.
local _pending_intent  = nil
local _file_ready      = false
local _source_snapshot = nil
-- The bytes the page was opened on, kept when they refuse every save.
local _opened_content = nil
-- Personal source-default priority, read from _shared/hotstrings/data/catalogue/priority.json by
-- the caller (init.lua) and forwarded to the UI as the priority field's
-- placeholder — never hardcoded here.
local _default_priority = nil
-- { actions = fn, workflows = fn } returning the { value, label } choices an
-- entry's action picker offers; nil until the boot wires them, and then the
-- page shows no picker (an editor opened without the shortcut engine).
local _choice_sources = nil

--- Releases one exact native bridge callback before dropping its Lua owner.
--- @param usercontent any Candidate or committed usercontent controller.
--- @return boolean released Whether callback release completed.
local function release_usercontent(usercontent)
	if not usercontent or type(usercontent.setCallback) ~= "function" then
		Logger.error(LOG, "Cannot release webview usercontent callback.")
		return false
	end
	local released = pcall(function() usercontent:setCallback(nil) end)
	if not released then
		Logger.error(LOG, "Failed to release webview usercontent callback.")
	end
	return released
end

--- Returns the group name personal hotstrings are registered under.
--- Read from the keymap module so the editor and the boot loader cannot drift.
--- Public so the invariant "the editor reloads into the boot group" is
--- assertable without reaching into the private message handler.
---
--- Declared BELOW _keymap on purpose: a function written above that local binds
--- the nil global of the same name, and would silently always return the
--- fallback. That is the closure-before-local trap this driver keeps hitting.
--- @return string
function M.get_reload_group_name()
	if type(_keymap) == "table" and type(_keymap.PERSONAL_GROUP_NAME) == "string" then
		return _keymap.PERSONAL_GROUP_NAME
	end
	return PERSONAL_GROUP_FALLBACK
end

-- Callbacks
local _update_menu     = nil
local _update_pref     = nil
local _on_focus_change = nil

--- Invokes one external editor controller through the central visible boundary.
--- @param label string Context included in the ERROR log on failure.
--- @param callback function|nil External controller callback.
--- @param ... any Callback arguments.
local function invoke_controller(label, callback, ...)
	if type(callback) ~= "function" then return end
	Logger.callback(LOG, label, callback, ...)
end

--- Publishes whether the trigger field records the keys. The page reports the
--- trigger field only (_shared/ui/hotstring_editor/script.js): while it has the
--- focus the keymap withholds the emulation and the hotstrings, so typing an
--- existing trigger there never expands it, while every other field of the
--- editor types like any application (maintainer decision of 2026-11-25).
--- @param focused boolean Whether the trigger field has the focus.
local function publish_focus(focused)
	if type(_keymap) ~= "table" or type(_keymap.set_recording_field) ~= "function" then
		Logger.error(LOG, "The trigger field cannot record raw keys: the keymap has no recording-field claim.")
	else
		-- The claim is held under the editor's own name, its apps.manifest.json
		-- id, as the Linux bridge holds it under APP_NAME.
		_keymap.set_recording_field(LOG, focused)
	end
	invoke_controller("Hotstring focus change", _on_focus_change, focused)
end

-- UI Preferences
local _prefs = {
	trigger_char    = STAR_CANONICAL,
	compact_view    = false,
	auto_close      = false,
	default_section = nil,
}





-- ======================================
-- ======================================
-- ======= 2/ Data Layer & Models =======
-- ======================================
-- ======================================



-- ================================
-- ===== 2.1) File Management =====
-- ================================

--- Returns an empty TOML configuration structure for hotstrings.
--- @return table The default empty configuration.
local function empty_toml_data()
	return {
		meta = { description = i18n.get("editor.hotstrings.meta_desc") },
		sections_order = {},
		sections = {}
	}
end

--- Ensures the configuration file exists without replacing an unreadable source.
--- @return boolean ready True only after a readable file or exact missing-file creation.
local function ensure_file()
	_opened_content = nil
	if type(_toml_path) ~= "string" or _toml_path == "" then return false end

	local read_ok, content, read_status = pcall(FileSystem.read_with_status, _toml_path)
	-- A read that raised is told like one that answers an error.
	if not read_ok then read_status = "error" end
	if read_status == "ok" and type(content) == "string" then
		_source_snapshot, _opened_content = { status = "ok", content = content }, content
		return true
	end
	if read_status ~= "absent" then
		_source_snapshot = nil
		Logger.error(LOG, "Personal hotstrings file could not be read; editor remains read-only "
			.. "(failure content withheld).")
		return false
	end

	local write_ok, written = pcall(toml_writer.create_if_absent, _toml_path, empty_toml_data())
	if not write_ok or written ~= true then
		_source_snapshot = nil
		Logger.error(LOG, "Personal hotstrings baseline publication did not commit.")
		return false
	end
	local verify_ok, committed_content, committed_status = pcall(
		FileSystem.read_with_status,
		_toml_path
	)
	if not verify_ok or committed_status ~= "ok" or type(committed_content) ~= "string" then
		_source_snapshot = nil
		Logger.error(LOG, "Personal hotstrings baseline could not be read back exactly.")
		return false
	end
	_source_snapshot, _opened_content = { status = "ok", content = committed_content }, committed_content
	return true
end



-- ================================
-- ===== 2.2) Data Formatting =====
-- ================================

--- Normalizes the output string by replacing line breaks and parsing alias tokens.
--- A template output keeps its own lowercase tokens ({enter}, {tab}): renaming
--- {enter} to the command {Enter} makes it an unknown template variable.
--- @param s string The raw output string.
--- @param template boolean The entry is an output template.
--- @return string The normalized string with explicit {Token} syntax.
local function normalise_output(s, template)
	if type(s) ~= "string" then return "" end
	if template == true then
		return (s:gsub("\r\n", "{enter}"):gsub("\r", "{enter}"):gsub("\n", "{enter}"):gsub("\t", "{tab}"))
	end
	
	s = s:gsub("\r\n", "{Enter}"):gsub("\r", "{Enter}"):gsub("\n", "{Enter}"):gsub("\t", "{Tab}")
	
	local aliases = {
		esc="Escape", escape="Escape",
		bs="BackSpace", backspace="BackSpace",
		del="Delete",  delete="Delete",
		["return"]="Enter", enter="Enter",
		left="Left", right="Right", up="Up", down="Down",
		home="Home", ["end"]="End", tab="Tab",
	}
	
	s = s:gsub("{([^}]+)}", function(name)
		local c = aliases[name:lower()]
		return "{" .. (c or name) .. "}"
	end)
	return s
end

--- Loads and formats data from the TOML file to be injected into the JS frontend.
--- @param open_mode string The mode in which the editor was opened ("shortcut" or "menu").
--- @return table The structured data for the JS frontend.
local function load_js_data(open_mode)
	_file_ready = ensure_file()
	local raw = {}

	if _file_ready and type(_toml_path) == "string" then
		local ok, parsed, parse_status = pcall(toml_reader.parse, _toml_path)
		-- A line the reader skipped alone is not in the page: a save would erase it.
		if ok and type(parsed) == "table" and parse_status == true and parsed.refused_lines == nil then
			local verify_ok, current, current_status = pcall(
				FileSystem.read_with_status,
				_toml_path
			)
			local source_unchanged = verify_ok and current_status == "ok"
				and type(_source_snapshot) == "table"
				and _source_snapshot.status == "ok"
				and current == _source_snapshot.content
			if source_unchanged then
				raw = parsed
			else
				_file_ready = false
				_source_snapshot = nil
				Logger.error(LOG, "Personal hotstrings changed while the editor snapshot was loading.")
			end
		else
			raw, _file_ready = ReadableSource.parse(FileSystem.read_with_status(_toml_path)) or raw, false
			_source_snapshot = nil
			Logger.error(LOG, "Personal hotstrings parse failed; editor remains read-only "
				.. "(failure content withheld).")
		end
	end
	
	local sections = {}
	if type(raw.sections_order) == "table" then
		for _, name in ipairs(raw.sections_order) do
			if name ~= "-" and type(raw.sections) == "table" and type(raw.sections[name]) == "table" then
				local sec = raw.sections[name]
				local entries = {}
				
				if type(sec.entries) == "table" then
					for _, e in ipairs(sec.entries) do
						table.insert(entries, {
							trigger           = type(e.trigger) == "string" and e.trigger or "",
							output            = normalise_output(e.output, e.template == true),
							is_word           = (e.is_word == true),
							auto_expand       = (e.auto_expand == true),
							is_case_sensitive = (e.is_case_sensitive == true),
							final_result      = (e.final_result == true),
							is_case_sensitive_strict = (e.is_case_sensitive_strict == true),
							-- The opt-in output template (packages/features/hotstrings/docs/hotstring-templates.md).
							template          = (e.template == true),
							alternatives      = e.alternatives,
							pick              = e.pick,
							-- Optional per-hotstring collision priority; nil (omitted
							-- from the JSON) when the entry inherits the source default.
							priority          = type(e.priority) == "number" and e.priority or nil,
							action            = e.action,
							workflow          = e.workflow,
							erase_trigger     = ActionEntry.erase_of(e),
							-- Off when the file says `enabled = false`.
							enabled           = e.enabled ~= false,
						})
					end
				end
				
				table.insert(sections, {
					name        = name, 
					description = type(sec.description) == "string" and sec.description or name, 
					entries     = entries,
				})
			end
		end
	end
	
	-- Personal source-default priority surfaced as the priority field's placeholder
	-- (what a blank entry inherits). Prefer the value the caller read from
	-- _shared/hotstrings/data/catalogue/priority.json; fall back to the engine value (kept in sync
	-- with that same file by the parity gate). Never hardcoded here.
	local default_priority = _default_priority
	if type(default_priority) ~= "number"
		and type(_keymap) == "table" and type(_keymap.source_priority) == "function" then
		local ok, v = pcall(_keymap.source_priority, "personal")
		if ok and type(v) == "number" then default_priority = v end
	end

	return {
		sections         = sections,
		trigger_char     = _prefs.trigger_char,
		star             = STAR_CANONICAL,
		compact_view     = _prefs.compact_view,
		auto_close       = _prefs.auto_close,
		default_section  = _prefs.default_section,
		default_priority = default_priority,
		open_mode        = open_mode or "menu",
		-- The hotstring palette's New (filled) or Edit (by trigger), once.
		intent           = _pending_intent,
		-- The page asks the host which system it runs on (the template panel's
		-- availability and shortcut modifiers depend on it).
		platform         = "macos",
		-- WKWebView opens no file input here: the import dialog asks this host.
		file_picker      = true,
		actions          = _choice_sources and _choice_sources.actions() or nil,
		workflows        = _choice_sources and (_choice_sources.workflows() or {}) or nil,
		-- The tools the import dialog names first: existence checks only.
		import_detected  = require("hotstrings.engine.catalogue.import_sources").detected(),
	}
end

--- Converts the frontend JS state back into a TOML-compatible Lua table structure.
--- @param save_data table The data received from the JS frontend.
--- @return table The TOML-compatible structure.
local function js_to_toml(save_data)
	local data = {
		meta = { description = i18n.get("editor.hotstrings.meta_desc") },
		sections_order = save_data.sections_order,
		sections = {}
	}
	
	for _, name in ipairs(data.sections_order) do
		local s = save_data.sections[name]
		if name ~= "-" then
			data.sections[name] = {
				description = type(s.description) == "string" and s.description or name,
				entries     = s.entries,
			}
		end
	end
	
	return data
end





-- =====================================
-- =====================================
-- ======= 3/ Bridge & Messaging =======
-- =====================================
-- =====================================



-- ============================
-- ===== 3.1) JS Updaters =====
-- ============================

--- Pushes the current state to the active Webview frontend.
--- @param owner table Exact native session.
--- @param webview userdata Native recipient.
--- @param method string Fixed frontend method name.
--- @param data table Frontend payload.
--- @return boolean submitted
local function submit_data(owner, webview, method, data)
	if not owner_is_current(owner) or not webview then return false end
	owner.javascript_failures = owner.javascript_failures or {}
	local function report(category)
		local key = method .. ":" .. category
		if owner.javascript_failures[key] then return end
		owner.javascript_failures[key] = true
		Logger.error(LOG, "Hotstring editor JavaScript %s %s (payload withheld; repeats suppressed).", method, category)
	end
	local encoded, json = pcall(hs.json.encode, data)
	if not encoded or type(json) ~= "string" then report("encoding failed"); return false end
	if not owner_is_current(owner) then return false end
	local executed = true
	local submitted, result = pcall(function()
		return webview:evaluateJavaScript("if(window." .. method .. ") window." .. method .. "(" .. json .. ")", function(_, script_error)
			if WebviewResult.is_error(script_error) then executed = false; report("execution failed") end
		end)
	end)
	if not submitted then report("submission raised"); return false end
	if result ~= webview then report("submission refused"); return false end
	return executed and owner_is_current(owner)
end

--- Pushes only preferences, preserving unsaved edits and the source snapshot.
local function push_update_to_webview()
	local owner, webview = _owner, _webview
	if not owner_is_current(owner) or not webview then return end
	submit_data(owner, webview, "updatePreferences", {
		trigger_char = _prefs.trigger_char,
		compact_view = _prefs.compact_view,
		auto_close = _prefs.auto_close,
		default_section = _prefs.default_section,
	})
end



-- ===============================
-- ===== 3.2) Message Router =====
-- ===============================

--- Handles incoming messages/actions from the JS frontend.
--- @param msg table The message payload containing "action" and "data".
local function handle_message(msg, owner)
	if not owner_is_current(owner) then return end
	if type(msg) ~= "table" then return end
	local action, data = msg.action, msg.data

	if action == "ready" then
		if not _webview then return end
		local webview = _webview
		local mode = type(msg.open_mode) == "string" and msg.open_mode or _pending_mode
		submit_data(owner, webview, "initData", load_js_data(mode))
		_pending_intent = nil
		return
	end

	if action == "save" then
		-- The page's automatic close follows its save without waiting for an
		-- answer: until these bytes are committed, the draft lives only in the page.
		owner.save_refused = true
		local valid, reason = SaveValidation.validate(data)
		if not valid then
			if not owner.invalid_save_reported then
				owner.invalid_save_reported = true
				Logger.error(LOG, "Personal hotstrings save refused: malformed %s (payload withheld; repeats suppressed).", reason)
				if owner_is_current(owner) then
					pcall(notifications.notify, i18n.get("editor.hotstrings.save_error"), nil, "error")
				end
			end
			return false
		end
		if type(_toml_path) ~= "string" or _toml_path == "" then return end
		if not _file_ready then
			Logger.error(LOG, "Personal hotstrings save refused because the source is not readable.")
			pcall(notifications.notify, i18n.get("editor.hotstrings.save_error"),
				ReadableSource.save_refusal(_opened_content, i18n.get), "error")
			return
		end
		
		if type(_source_snapshot) ~= "table" then
			Logger.error(LOG, "Personal hotstrings save refused without an exact source snapshot.")
			pcall(notifications.notify, i18n.get("editor.hotstrings.save_error"), nil, "error")
			return
		end
		local toml_data = js_to_toml(data)
		if not owner_is_current(owner) then return end
		local ok_write, written, write_err, committed_content = pcall(
			toml_writer.write_if_unchanged,
			_toml_path,
			toml_data,
			_source_snapshot
		)
		if not owner_is_current(owner) then return end
		
		if ok_write and written == true and type(committed_content) == "string" then
			_source_snapshot, _opened_content = { status = "ok", content = committed_content }, committed_content
			owner.save_refused = false
			local reload_ok, reloaded, reload_cause = xpcall(function()
				if type(_keymap) ~= "table" or type(_keymap.reload_toml) ~= "function" then
					return false, "the keymap reload API is unavailable"
				end
				-- The registry owns disable + load as one transaction. If parsing or
				-- indexing fails, the exact old mappings remain live instead of leaving
				-- the personal group half-disabled.
				return _keymap.reload_toml(M.get_reload_group_name(), _toml_path)
			end, debug.traceback)
			if not owner_is_current(owner) then return end
			if not reload_ok or reloaded ~= true then
				local cause = reload_cause or "the registry refused; its own line names the step"
				-- A raised error may quote personal mappings; only its kind is logged.
				if not reload_ok then cause = "the reload raised (details withheld)" end
				Logger.error(LOG, "Personal hotstrings were saved but the live group reload rolled back (%s).", cause)
				pcall(notifications.notify, i18n.get("editor.hotstrings.save_error"), nil, "error")
				return
			end
			if type(_update_menu) == "function" then
				local update_menu = _update_menu
				local scheduled = DeferredWork.after(0, function()
					local updated, update_err = xpcall(update_menu, debug.traceback)
					if not updated then
						Logger.error(LOG, "Deferred menu refresh failed: %s.", tostring(update_err))
					end
				end, "hotstring_editor.refresh_menu")
				if scheduled ~= true then
					Logger.error(LOG, "Deferred menu refresh could not be scheduled.")
				end
			end
		else
			Logger.error(LOG, "Personal hotstring publication was refused: %s.", tostring(ok_write and write_err or written))
			pcall(notifications.notify, i18n.get("editor.hotstrings.save_error"),
				ReadableSource.save_refusal(_opened_content, i18n.get), "error")
		end
		return
	end

	if action == "save_pref" then
		if type(data) ~= "table" then return false end
		local key, value = data.key, data.value
		if (key == "compact_view" or key == "auto_close") and type(value) == "boolean" then
			_prefs[key] = value
		elseif key == "default_section" and (value == nil or type(value) == "string") then
			_prefs.default_section = value
		else
			Logger.warn(LOG, "Hotstring editor preference message was malformed; no change applied.")
			return false
		end
		invoke_controller("Hotstring preference update", _update_pref, data)
		return
	end

	if action == "window_focus" then
		_is_focused = (type(data) == "table" and data.focused == true)
		publish_focus(_is_focused)
		return
	end

	if action == "metrics.backup_now" then
		-- Answered later: the copy runs in children of the driver
		local webview = _webview
		require("metrics.adapters.transfer_host").service().backup.now(function(result)
			submit_data(owner, webview, "metricsBackupResult", result)
		end)
		return
	end
	local webview = _webview
	if EditorRequests.handle({
		push = function(function_name, payload) return submit_data(owner, webview, function_name, payload) end,
		read_clipboard = function() return Clipboard.read_for_display() end,
		save_path = function(default_name)
			return FilePanel.save_file(i18n.get("editor.hotstrings.export"), default_name)
		end,
		write_file = function(path, text) return FileSystem.write(path, text) == true end,
		pick_files = function() return FilePanel.choose_files(i18n.get("import.choose_files")) end,
		read_file = function(path)
			local bytes, status = FileSystem.read_with_status(path, nil, IMPORT_FILE_MAX_BYTES)
			return status == "ok" and bytes or nil
		end,
		read_store = function() return FileSystem.read_with_status(EditorRequests.store_path(_toml_path)) end,
		write_store = function(text)
			if SaveValidation.write_drafts(FileSystem, EditorRequests.store_path(_toml_path), text, owner.save_refused) then return true end
			pcall(notifications.notify, i18n.get("editor.hotstrings.save_error"), nil, "error")
		end,
	}, action, data) then return end

	if action == "close" then
		-- Only the shortcut auto-close sends this, right after its save. Closing on
		-- a refused save would destroy the only copy of the draft (audit MVB-002):
		-- the window stays open with the entry the user can save again.
		if owner.save_refused then
			Logger.warn(LOG, "Hotstring editor kept open: its last save was refused, the draft would be lost.")
			return false
		end
		M.close()
	end
end





-- ====================================
-- ====================================
-- ======= 4/ Webview Lifecycle =======
-- ====================================
-- ====================================

--- Opens the Hotstring Editor window.
--- @param open_mode string|nil The context of opening ("menu" or "shortcut").
--- @param intent table|nil Internal: the palette request set by M.open_with_intent.
local function open_editor(open_mode, intent)
	if _owner and (_owner.constructing or _owner.closing) then return false end
	_pending_mode = type(open_mode) == "string" and open_mode or "menu"
	_pending_intent = intent

	-- Early return: Reuse the webview if it is already open to strictly preserve user input and focus
	-- This completely bypasses any Javascript evaluation or reloading keeping the text intact
	if _webview and owner_is_current(_owner) then
		local owner = _owner
		-- An open editor keeps its document; the palette's request opens its form there.
		if _pending_intent ~= nil then
			submit_data(owner, _webview, "openIntent", _pending_intent)
			_pending_intent = nil
		end
		ui_builder.force_focus(_webview, false, {
			is_current = function() return owner_is_current(owner) end,
		})
		-- An open window keeps its page; the tray's import row opens the
		-- page's import dialog in it.
		if _pending_mode == "import" then
			_pending_mode = "menu"
			return submit_data(owner, _webview, "HotstringImportWizard.open", {})
		end
		return owner_is_current(owner)
	end
	if (_webview or _usercontent) and M.close() ~= true then
		Logger.error(LOG, "Cannot open hotstring editor while bridge cleanup remains pending.")
		return false
	end

	-- Fail before acquiring a native controller. A missing manifest entry has no
	-- webview to own or eventually release that controller.
	local geo = ui_builder.get_app_geometry("hotstring_editor")
	if not geo then return false end

	-- Initialize the User Content bridge
	local ok_uc, uc = pcall(hs.webview.usercontent.new, "hsEditor")
	if not ok_uc or not uc then
		Logger.error(LOG, "Failed to create webview usercontent bridge.")
		return false
	end

	local owner = { constructing = true }
	_owner = owner
	local callback_ok = pcall(function()
		uc:setCallback(function(message)
			if not owner_is_current(owner) or owner.constructing then return end
			if message and type(message.body) == "table" then
				local body = message.body
				if body.action == "ready" then body.open_mode = _pending_mode end
				handle_message(body, owner)
			end
		end)
	end)
	if not callback_ok then
		Logger.error(LOG, "Failed to register webview usercontent callback.")
		release_usercontent(uc)
		if _owner == owner then _owner = nil end
		return false
	end

	-- Prepare standardized UI styles
	local masks = hs.webview.windowMasks
	local window_style = (masks["titled"] or 1) + (masks["closable"] or 2) + (masks["resizable"] or 8) + (masks["miniaturizable"] or 4)

	-- Stage both native owners locally. Module state becomes visible only after
	-- the factory returns the webview that owns this exact controller.
	local webview
	local closed = false
	local show_ok, candidate = xpcall(function()
		return ui_builder.show_webview({
			delete_on_close = true,
			frame       = ui_builder.get_centered_frame(geo.width, geo.height),
			title       = i18n.get("editor.hotstrings.window_title"),
			style_masks = window_style,
			usercontent = uc,
			assets_dir = ASSETS_DIR,
			is_current = function() return owner_is_current(owner) end,
			on_webview_created = function(created)
				webview = created
				return owner_is_current(owner)
			end,
			on_close   = function()
				if webview and _closing_webview == webview then return end
				closed = true
				owner.retired = true
				if _owner ~= owner or owner.constructing then return end
				if _webview == webview then _webview = nil end
				_is_focused = false
				M.close()
				publish_focus(false)
			end,
		})
	end, debug.traceback)
	owner.constructing = false
	if show_ok == true and candidate then webview = candidate end
	if show_ok ~= true or not candidate or closed or owner.retired then
		owner.retired = true
		if webview then _webview = webview end
		_usercontent = uc
		M.close()
		if show_ok ~= true then Logger.error(LOG, "Failed to create hotstring editor webview.") end
		return false
	end
	_usercontent = uc
	_webview = webview
	return true
end

--- Opens the Hotstring Editor window.
--- @param open_mode string|nil The context of opening ("menu" or "shortcut").
function M.open(open_mode)
	return open_editor(open_mode, nil)
end

--- Opens the editor on the hotstring palette's request, or the shortcut's with
--- the selected text (source "selection"), bringing it forward.
--- @param intent table { kind = "create", trigger, output, source?, too_long? } or { kind = "edit", trigger }.
function M.open_with_intent(intent)
	if type(intent) ~= "table" or (intent.kind ~= "create" and intent.kind ~= "edit")
		or type(intent.trigger) ~= "string" or (intent.kind == "create" and type(intent.output) ~= "string") then
		error("hotstring editor: not a palette intent", 2)
	end
	return open_editor("menu", intent)
end

--- Returns true when the editor window is currently open.
--- @return boolean
function M.is_open()
	return _webview ~= nil and owner_is_current(_owner)
end

--- The open window, for ui/window_toggle (nil when closed).
--- @return userdata|nil view
function M.window()
	if _webview ~= nil and owner_is_current(_owner) then return _webview end
	return nil
end

--- Closes the Hotstring Editor window and cleans up resources.
--- @return boolean committed
function M.close()
	local owner = _owner
	if owner and owner.closing then return false end
	if owner then
		owner.retired = true
		if owner.constructing then return false end
		owner.closing = true
	end
	local webview = _webview
	local usercontent = _usercontent
	if webview then
		if type(webview.delete) ~= "function" then
			if owner then owner.closing = false end
			Logger.error(LOG, "Hotstring editor close refused; owned WebView has no delete method.")
			return false
		end
		_closing_webview = webview
		local ok, err = xpcall(function() webview:delete() end, debug.traceback)
		if _closing_webview == webview then _closing_webview = nil end
		if owner then owner.closing = false end
		if not ok then
			Logger.error(LOG, "Hotstring editor close did not commit; exact WebView retained: %s.",
				tostring(err))
			return false
		end
		if _webview == webview then _webview = nil end
		_is_focused  = false
	end
	if usercontent and _usercontent == usercontent then
		if owner then owner.closing = true end
		local released = release_usercontent(usercontent)
		if owner then owner.closing = false end
		if not released then return false end
		_usercontent = nil
	end
	if _owner == owner then _owner = nil end
	if webview then publish_focus(false) end
	return true
end





-- =============================
-- =============================
-- ======= 5/ Public API =======
-- =============================
-- =============================

--- Initializes the module with the necessary dependencies and file paths.
--- @param toml_path string The absolute path to the hotstrings TOML file.
--- @param keymap_mod table Reference to the keymap module for hotkey reloading.
--- @param update_menu_fn function Callback to refresh the main menu UI.
--- @param default_priority number|nil Personal source-default priority, read from
---        _shared/hotstrings/data/catalogue/priority.json by the caller (shown as the field placeholder).
--- @param choice_sources table|nil { actions = fn, workflows = fn }: the action
---        picker's { value, label } choices, read each time the page opens.
function M.init(toml_path, keymap_mod, update_menu_fn, default_priority, choice_sources)
	assert(choice_sources == nil or (type(choice_sources.actions) == "function"
		and type(choice_sources.workflows) == "function"), "hotstring_editor.init: invalid choice sources")
	_toml_path   = toml_path
	_keymap      = keymap_mod
	_update_menu = update_menu_fn
	if type(default_priority) == "number" then _default_priority = default_priority end
	_choice_sources = choice_sources
	_file_ready = ensure_file()
end

--- Checks if the editor window is currently open.
--- @return boolean True if open, false otherwise.
function M.is_open() 
	return _webview ~= nil and owner_is_current(_owner)
end

--- Checks if the editor's trigger field currently has the focus.
--- @return boolean True if focused, false otherwise.
function M.is_editor_focused()
	return _is_focused
end

--- Sets the callback for menu UI updates.
--- @param fn function The callback function.
function M.set_update_menu(fn)     _update_menu = fn     end

--- Sets the callback for preference updates.
--- @param fn function The callback function.
function M.set_update_pref(fn)     _update_pref = fn     end

--- Sets an observer of the trigger field's focus, called after the keymap claim.
--- @param fn function The callback function taking a boolean (focused).
function M.set_on_focus_change(fn) _on_focus_change = fn end

--- Sets the character used as the trigger indicator in the UI.
--- @param char string The trigger character (defaults to STAR_CANONICAL).
function M.set_trigger_char(char)
	_prefs.trigger_char = type(char) == "string" and char or STAR_CANONICAL
	push_update_to_webview()
end

--- Sets the default section to select when opened via shortcut.
--- @param section_name string|nil The target section name, or nil for main view.
function M.set_default_section(section_name)
	_prefs.default_section = type(section_name) == "string" and section_name or nil
	push_update_to_webview()
end

--- Sets whether the editor should automatically close after adding an entry via shortcut.
--- @param bool boolean True to enable auto-close.
function M.set_close_on_add(bool)
	_prefs.auto_close = (bool == true)
	push_update_to_webview()
end

--- Batch sets the UI preferences.
--- @param prefs table A table containing compact_view, auto_close, and default_section.
function M.set_ui_prefs(prefs)
	if type(prefs) ~= "table" then return end
	if type(prefs.compact_view) == "boolean" then _prefs.compact_view    = prefs.compact_view    end
	if type(prefs.auto_close)   == "boolean" then _prefs.auto_close      = prefs.auto_close      end
	if type(prefs.default_section) == "string" or prefs.default_section == nil then 
		_prefs.default_section = prefs.default_section 
	end
end

return M
