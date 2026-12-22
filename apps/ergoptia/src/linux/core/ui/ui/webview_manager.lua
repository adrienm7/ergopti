--- core/ui/ui/webview_manager.lua

--- ==============================================================================
--- MODULE: WebView Manager (Linux)
--- DESCRIPTION:
--- Manages the lifecycle of WebKitGTK-based webview windows. Registers bridge
--- handlers for JS↔Lua communication, loads shared HTML/UI apps via
--- webkit_host.lua, and routes messages from the JS host_bridge.js to the
--- appropriate bridge handler module.
---
--- This module handles both the pure-Lua bridge routing (testable on any
--- platform) AND the native GTK/WebKit2GTK window creation (requires lgi on
--- Linux). Bridge handlers remain directly testable without GTK, but a user
--- request to show a window fails unless a native window is actually created.
---
--- FEATURES & RATIONALE:
--- 1. Bridge registry: each JS→Lua message handler name (from host_bridge.js)
---    maps to a bridge handler module that implements on_message(payload).
--- 2. Window pool: tracks open webview windows by app name so show/hide/close
---    operations work without leaking resources.
--- 3. Shared HTML loading: delegates to webkit_host.build_app_html() for
---    asset inlining and i18n injection.
--- 4. Daemon state injection: passes engine, keystats, hotstrings_config, and
---    LLM references to bridge handlers so UIs can query/control daemon state.
--- 5. A refused window is delivered or explained, never a raw error: its
---    bridge's on_window_unavailable() delivers the content another way, or a
---    notice names the missing component (lgi, WebKitGTK 4.1), or, with both
---    present, a notice says the window could not open and where to look.
--- 6. While the start check recorded a component missing (gui_stack), the
---    tray rows that open a window without such a delivery are drawn greyed,
---    naming it (command_unavailable_reason, read by the menu renderer).
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local NativePath = require("core.fs.engine.native_path")
local Monotonic = require("core.logger.engine.monotonic")
local DisplayServer = require("core.ui.engine.display_server")
local LOG = "core.ui.ui.webview_manager"

-- Windows that open by themselves while the user may be typing: shown
-- without taking the keyboard focus.
local UNFOCUSED_APPS = { error_dialog = true }

-- The generated shared policy owns branding for every native host.
local WindowTitles = require("core.ui.engine.window_titles")

-- These receipts prepare page content only; GTK keeps the app's generic caption.
local ContextLookupOwner = rawget(WindowTitles, "presentation_for_app")
local ContextComposeOwner = rawget(WindowTitles, "compose")
local ContextKeyOwner = rawget(WindowTitles, "key_for_app")
local ContextPresentation = require("core.ui.engine.webview.presentation")
local ContextPrepareOwner = rawget(ContextPresentation, "prepare_contextual_title")
local _contextual_title_receipts = setmetatable({}, { __mode = "k" })
local ContextPrepareApi, ContextFieldsApi, ContextCurrentApi, ContextShowOwner, ContextCreateOwner, ContextWindowTitleOwner

--- Prepares declared page-title content through this manager's genuine receipt.
--- @param presentation_id string Declared action_picker context.
--- @param suffix string Ordinary one-line display data, never binding authority.
--- @param source_opts table Actual plain picker request retained for title-only custody.
--- @return table|nil Opaque empty receiving receipt.
function M.prepare_app_contextual_title(presentation_id, suffix, source_opts)
	if type(source_opts) ~= "table" or getmetatable(source_opts) ~= nil
		or rawget(source_opts, "presentation_id") ~= presentation_id
		or rawget(source_opts, "presentation_suffix") ~= suffix
		or rawget(source_opts, "title") ~= nil or rawget(source_opts, "label") ~= nil then return nil end
	local Presentation = ContextPresentation
	local I18n, Locale = require("core.i18n.engine.i18n"), require("core.i18n.engine.locale")
	local Core = require("core.i18n.engine.core")
	if type(I18n) ~= "table" or type(Locale) ~= "table" or type(Core) ~= "table" then return nil end
	local prepare, translate = ContextPrepareOwner, rawget(I18n, "get")
	local locale_get, locale_current = rawget(Locale, "get"), rawget(Locale, "current_locale")
	local core_get, core_current = rawget(Core, "get"), rawget(Core, "current_locale")
	local function owners_live()
		return getmetatable(source_opts) == nil
			and rawget(source_opts, "presentation_id") == presentation_id
			and rawget(source_opts, "presentation_suffix") == suffix
			and rawget(source_opts, "title") == nil and rawget(source_opts, "label") == nil
			and getmetatable(M) == nil and rawget(package.loaded, "core.ui.ui.webview_manager") == M
			and getmetatable(WindowTitles) == nil and rawget(package.loaded, "core.ui.engine.window_titles") == WindowTitles
			and getmetatable(Presentation) == nil and rawget(package.loaded, "core.ui.engine.webview.presentation") == Presentation
			and getmetatable(I18n) == nil and rawget(package.loaded, "core.i18n.engine.i18n") == I18n
			and getmetatable(Locale) == nil and rawget(package.loaded, "core.i18n.engine.locale") == Locale
			and getmetatable(Core) == nil and rawget(package.loaded, "core.i18n.engine.core") == Core
			and rawget(WindowTitles, "presentation_for_app") == ContextLookupOwner
			and rawget(WindowTitles, "compose") == ContextComposeOwner
			and rawget(WindowTitles, "key_for_app") == ContextKeyOwner
			and rawget(M, "window_title") == ContextWindowTitleOwner
			and rawget(Presentation, "prepare_contextual_title") == prepare and type(prepare) == "function"
			and rawget(I18n, "get") == translate and rawget(Locale, "get") == locale_get
			and rawget(Locale, "current_locale") == locale_current
			and rawget(Core, "get") == core_get and rawget(Core, "current_locale") == core_current
			and rawget(M, "prepare_app_contextual_title") == ContextPrepareApi
			and rawget(M, "contextual_title_fields") == ContextFieldsApi
			and rawget(M, "contextual_title_current") == ContextCurrentApi
			and rawget(M, "show") == ContextShowOwner and rawget(M, "_create_gtk_window") == ContextCreateOwner
	end
	if not owners_live() then return nil end
	local ok, prepared = pcall(prepare, WindowTitles, I18n, Locale, "action_picker",
		presentation_id, "linux", suffix, owners_live)
	if not ok or type(prepared) ~= "table" or getmetatable(prepared) ~= nil
		or type(rawget(prepared, "current")) ~= "function" or not owners_live()
		or prepared.current() ~= true then return nil end
	local receipt = {}
	_contextual_title_receipts[receipt] = { title = prepared.title, current = prepared.current }
	return receipt
end

--- Authenticates only receipts minted here against the retained Source cohort.
--- @param receipt table Opaque empty receiving receipt.
--- @return boolean current
function M.contextual_title_current(receipt)
	if type(receipt) ~= "table" or getmetatable(receipt) ~= nil or next(receipt) ~= nil
		or rawget(M, "contextual_title_current") ~= ContextCurrentApi then return false end
	local retained = _contextual_title_receipts[receipt]
	if retained == nil then return false end
	local ok, current = pcall(retained.current)
	return ok and current == true
end

--- Returns the prepared page title; it does not change any native window caption.
--- @param receipt table Opaque empty receiving receipt.
--- @return string|nil title
function M.contextual_title_fields(receipt)
	if not ContextCurrentApi(receipt) then return nil end
	return _contextual_title_receipts[receipt].title
end

local function contextual_title_live(app_name, receipt)
	return receipt == nil or (app_name == "action_picker" and ContextCurrentApi(receipt))
end

-- webkit_host provides HTML building and bridge name registry.
local webkit_host = require("core.ui.ui.webkit_host")
local SystemAppearance = require("core.ui.adapters.system_appearance")

-- The shared JSON codec for page messages, replies and the geometry manifest.
-- This used dkjson, loaded optionally, which is neither shipped nor installed:
-- every object a page posted became nil and no reply reached a page, so the
-- metrics windows stayed empty and the editors' buttons did nothing.
local Json = require("core.text.engine.json")


-- =========================================
-- =========================================
-- ======= 1/ State ========================
-- =========================================
-- =========================================

-- Per-app window registry: { [app_name] = { bridge, html, handler_module } }
local _windows = {}

-- Daemon state passed to bridge handlers.
local _daemon_state = {}

-- Whether GTK/WebKit2GTK is available (lgi loaded successfully).
local _gtk_available = false

-- lgi library reference (stored after successful probe, used by GTK operations).
local _lgi = nil

-- Native GTK window references: { [app_name] = { window, webview } }
local _gtk_windows = {}
local _gtk_pump_registered = false
local _native_ready = false
local _native_query_generation = 0
local _shutting_down = false
local _shutdown_gate_owner = nil

--- Whether this daemon is stopping on its own: the web view manager's
--- shutdown has begun, or the daemon asked for its own restart
--- (updater/engine/restarter.lua).
--- @return boolean
local function own_stop_in_progress()
	return _shutting_down or require("updater.engine.restarter").own_stop_requested()
end

-- Monotonic identity for each newly-created page context. A late blur or crash
-- callback from an older WebView must not release ownership acquired by its
-- replacement.
local _next_window_epoch = 0

-- Deferred producers publish only into their exact acknowledged document.
local DOCUMENT_APPS = { changelog = true, download_window = true, model_browser = true, personal_info_editor = true }
local _document_windows, _document_debts = {}, {}

--- Announces a native initialization error without writing to the failed page.
--- The notifier admits a command only; no actual desktop delivery is claimed.
local function notify_document_refusal(private_current)
	local state = _daemon_state
	local pause = type(state) == "table" and state.is_paused or nil
	if type(private_current) ~= "function" or type(pause) ~= "function" then return false end
	local function admit()
		if _daemon_state ~= state or state.is_paused ~= pause or private_current() ~= true then return false end
		local ok, paused = pcall(pause)
		return ok and paused == false and _daemon_state == state and state.is_paused == pause
			and private_current() == true
	end
	local loaded, admitted = pcall(function()
		local I18n, Notifier = require("core.i18n.engine.i18n"), require("platform.focus.application_notifier")
		if type(Notifier.send_owned) ~= "function" or not admit() then return false end
		local title, message = I18n.get("error_dialog.heading"), I18n.get("error_dialog.intro")
		if type(title) ~= "string" or title == "" or title == "error_dialog.heading"
			or type(message) ~= "string" or message == "" or message == "error_dialog.intro"
			or not admit() then return false end
		return Notifier.send_owned(message, { title = title, level = "error" }, admit) == true
	end)
	return loaded and admitted == true
end

local function retire_document_entry(entry, defer_close)
	if not entry then return false end
	if not entry.retired then
		entry.retired = true
		-- Revocation is immediate; native cleanup can retain its exact capabilities.
		if _document_windows[entry.app_name] == entry then _document_windows[entry.app_name] = nil end
		if entry.owner then _document_debts[entry] = true end
	end
	if not entry.owner then return true end
	if defer_close then return false end
	entry.close_allowed = true
	if entry.closing then return false end
	entry.closing = true
	local called, settled = pcall(function()
		if not entry.close_started then
			local accepted = entry.owner.on_settled(function() _document_debts[entry] = nil end)
			if accepted ~= true then return false end
			entry.close_started = true
		end
		return entry.owner.close()
	end)
	entry.closing = false
	if called and settled == true then _document_debts[entry] = nil end
	return called and settled == true
end

local function retire_document(app_name, epoch, view, defer_close)
	local entry = _document_windows[app_name]
	if not entry or (epoch ~= nil and entry.epoch ~= epoch) or (view ~= nil and entry.view ~= view) then return end
	retire_document_entry(entry, defer_close)
end

function M.capture_document_owner(app_name)
	local entry = _document_windows[app_name]
	return entry and entry.owner and entry.owner.capture() or nil
end

function M.document_owner_current(lease)
	if type(lease) ~= "table" then return false end
	for _, entry in pairs(_document_windows) do
		if entry.owner and entry.owner.current(lease) then return _document_windows[entry.app_name] == entry end
	end
	return false
end

--- Pure final owner fence; fresh native observations remain required separately.
function M.document_owner_retained(lease)
	if type(lease) ~= "table" then return false end
	for _, entry in pairs(_document_windows) do
		local native = _gtk_windows[entry.app_name]
		if entry.owner and entry.owner.retains(lease) then
			return _document_windows[entry.app_name] == entry and not entry.retired
				and native ~= nil and native.epoch == entry.epoch
				and native.webview == entry.view and native.window == entry.window
				and M.current_epoch(entry.app_name) == entry.epoch
		end
	end
	return false
end

--- Writes only to the exact retained native document, with a page-nonce guard.
function M.eval_owned_js(app_name, lease, js_code)
	local entry = _document_windows[app_name]
	if not entry or not entry.owner or type(js_code) ~= "string" or js_code == ""
		or not entry.owner.current(lease) then return false end
	local arguments = Json.encode({ entry.bridge, lease.generation, lease.token, lease.page_nonce })
	if type(arguments) ~= "string" then return false end
	local code = "if(typeof runLinuxOwnedDocumentEffect==='function')runLinuxOwnedDocumentEffect.apply(null,"
		.. arguments .. ".concat([function(){" .. js_code .. "}]));"
	local ok = pcall(entry.view.run_javascript, entry.view, code, nil, nil, nil)
	return ok and _document_windows[app_name] == entry and entry.owner.current(lease)
end

local function poll_documents()
	for _, entry in pairs(_document_windows) do if entry.owner then entry.owner.poll() end end
	for entry in pairs(_document_debts) do
		if entry.close_started and entry.owner.is_settled() then _document_debts[entry] = nil end
	end
end

-- Try to load lgi for GTK/WebKit2GTK access (only available on Linux).
local function _probe_gtk()
	local ok, lgi = pcall(require, "lgi")
	if not ok then
		Logger.debug(LOG, "lgi not available — webview rendering disabled (pure-Lua bridge mode).")
		return false
	end
	local read, native = pcall(function() return lgi.WebKit2 end)
	if not read then
		Logger.debug(LOG, "lgi.WebKit2 not available — webview rendering disabled.")
		return false
	end
	if require("core.ui.engine.gui_stack").display_absent(lgi) then
		Logger.debug(LOG, "GTK has no display to draw on — webview rendering disabled.")
		return false
	end
	_lgi = lgi
	Logger.success(LOG, "GTK/WebKit2GTK available via lgi — webview rendering enabled.")
	return true, type(native) == "table" or type(native) == "userdata"
end





-- ==========================================
-- ==========================================
-- ======= 2/ Bridge Handler Registry =======
-- ==========================================
-- ==========================================

--- Resolves the driver root from this module's location.
--- @return string Absolute path to the linux driver root.
local function _driver_root()
	local src = debug.getinfo(1, "S").source
	if src:sub(1, 1) == "@" then src = src:sub(2) end
	-- One level up from ui/, not three: the manager moved out of modules/ui/ when
	-- the driver's UI was reorganised by feature to match macOS and Windows, and a
	-- stale depth here resolves to a directory that exists but holds nothing —
	-- which is how every other wrong-depth path in this driver failed.
	-- A backslash is a Linux filename byte: it neither splits nor is rewritten.
	if NativePath.basename(src) == "webview_manager.lua" then src = NativePath.dirname(src) or "" end
	if NativePath.basename(src) ~= "ui" then return "." end
	local feature = NativePath.dirname(src) or ""
	if NativePath.basename(feature) ~= "ui" then return "." end
	local core = NativePath.dirname(feature) or ""
	if NativePath.basename(core) ~= "core" then return "." end
	return NativePath.dirname(core) or "."
end

--- Where each shared-UI app's bridge lives, as an explicit table rather than a
--- composed string.
---
--- The module name used to be built as
--- `"modules.ui.bridge_handlers." .. app_name .. "_bridge"`, which meant no
--- bridge module name appeared as a literal anywhere — so a rename that moved
--- them all found nothing to rewrite here, and the drivers' own gates could not
--- see the dependency either. It is the same composed-name trap that made two
--- menu-manifest sections look unreferenced and Windows look short of thirteen
--- gesture actions it implements.
---
--- The keys ARE the directory names under `_shared/ui/`, and that is not a
--- stylistic preference: `webkit_host.resolve_app_dir()` builds
--- `_shared/ui/<key>/index.html` and the window shows an error page when it is
--- not there. Until 2026-08-05 this table said otherwise, and its own comment
--- called it a feature — "four app names do not equal their directory". Three of
--- those four (`dl`, `token`, `hotstrings_config`) were names with a working
--- bridge and no page, and the one that was actually called opened the hotstring
--- delays-and-colours window as "Error: app 'hotstrings_config' not found".
---
local BRIDGE_MODULES = {
	config_cleanup        = "settings.ui.cleanup",
	action_picker         = "shortcuts.ui.action_picker.bridge",
	changelog             = "updater.ui.changelog.bridge",
	download_window       = "updater.ui.download_window.bridge",
	emulation_picker      = "layouts.ui.emulation_picker",
	ergotype              = "layouts.ui.ergotype",
	error_dialog          = "diagnostics.ui.error_dialog",
	field_report          = "diagnostics.ui.field_check.field_report",
	healthcheck           = "diagnostics.ui.healthcheck.bridge",
	hotstring_editor      = "hotstrings.ui.hotstring_editor.bridge",
	hotstring_palette     = "hotstrings.ui.hotstring_palette",
	-- Keyed by the DIRECTORY name. It read "hotstrings_config" until 2026-08-05,
	-- which gave that name a working bridge and no page: resolve_app_dir() looks
	-- for _shared/ui/<name>/index.html and there is no _shared/ui/hotstrings_config,
	-- so every caller using it got a window rendering "Error: app not found" while
	-- the bridge behind it was perfectly healthy. A half-registered name is worse
	-- than an unregistered one — it looks supported at the only place anyone checks.
	hotstrings_config_window = "hotstrings.ui.hotstrings_config_window.bridge",
	metrics_apps          = "metrics.ui.metrics_apps.bridge",
	metrics_typing        = "metrics.ui.metrics_typing.bridge",
	model_browser         = "ai.ui.model_browser.bridge",
	onboarding            = "onboarding.ui.bridge",
	layout_manager        = "layouts.ui.layout_manager.bridge",
	layout_editor_window  = "layouts.ui.layout_manager.editor_bridge",
	paths_editor          = "settings.ui.paths_editor.bridge",
	personal_info_editor  = "hotstrings.ui.personal_info_editor.bridge",
	numeric_prompt        = "core.ui.ui.numeric_prompt",
	prompt_editor         = "ai.ui.prompt_editor.bridge",
	shortcut_sequences_editor = "shortcuts.ui.sequences_editor",
	user_workflows        = "shortcuts.ui.user_workflows_bridge",
	keep_awake_library    = "core.ui.ui.keep_awake_library_bridge",
	update_check          = "updater.ui.update_check",
}

--- Loads a bridge handler module by pcall-requiring it.
--- @param app_name string The shared-UI app directory name.
--- @return table|nil The handler module, or nil if not found.
local function _load_handler(app_name)
	local module_name = BRIDGE_MODULES[app_name]
	if not module_name then
		Logger.warn(LOG, "No bridge module declared for app '%s'.", tostring(app_name))
		return nil
	end
	local ok, mod = pcall(require, module_name)
	if ok and type(mod) == "table" and type(mod.on_message) == "function" then
		Logger.debug(LOG, "Bridge handler loaded: %s", module_name)
		return mod
	end
	Logger.warn(LOG, "Bridge handler not found or invalid: %s", module_name)
	return nil
end

--- Opens an app through its bridge, which prepares the session its page asks
--- for: how an engine opens a window without naming the UI module behind it.
--- @param app_name string The shared-UI app directory name.
--- @param options table|nil What the bridge's open() takes.
--- @return boolean opened
function M.open_app(app_name, options)
	local handler = _load_handler(app_name)
	return type(handler) == "table" and type(handler.open) == "function" and handler.open(options) == true
end

--- Names the bridge module an app loads, so a test can stand in for it
--- without restating the table above.
--- @param app_name string The shared-UI app directory name.
--- @return string|nil The bridge module name, or nil for an undeclared app.
function M._bridge_module_for_test(app_name)
	return BRIDGE_MODULES[app_name]
end


-- =========================================
-- =========================================
-- ======= 3/ Window Management ============
-- =========================================
-- =========================================

local function gate_owner_current(owner)
	if not owner then return true end
	local gate = _daemon_state.input_capture_gate
	return gate == owner.gate and (type(gate) ~= "table" or gate.release == owner.release)
end

local function _release_app_ownership(app_name, epoch, owner)
	local gate = _daemon_state.input_capture_gate
	if not gate_owner_current(owner) then return false end
	if type(gate) ~= "table" or type(gate.release) ~= "function" then return true end
	local release = gate.release
	local ok, accepted = pcall(release, app_name, epoch)
	if not ok then
		Logger.error(LOG, "Input ownership release for '%s' refused.", tostring(app_name))
		return false
	end
	if accepted ~= true or _daemon_state.input_capture_gate ~= gate or gate.release ~= release then
		Logger.debug(LOG, "Ignored stale input release for '%s' at epoch %s.",
			tostring(app_name), tostring(epoch))
		return false
	end
	return true
end

--- Returns the current page-context epoch for an application.
--- @param app_name string
--- @return number|nil
function M.current_epoch(app_name)
	return _windows[app_name] and _windows[app_name].epoch or nil
end

--- Returns whether the exact native page has completed acquisition without debt.
--- @param app_name string Stable page owner.
--- @param epoch number Exact page identity.
--- @return boolean current
function M.page_current(app_name, epoch)
	local owned, native = _windows[app_name], _gtk_windows[app_name]
	return owned ~= nil and gate_owner_current(owned.gate_owner)
		and native ~= nil and native.epoch == epoch and not native.settled
		and not native.view_settled and native.registration == true and native.signal_id ~= nil
		and owned.epoch == epoch and not owned.acquiring
		and not owned.closing and not owned.debt and not owned.failed
end

-- Exported for the pure-Lua lifecycle regression harness.
M._release_app_ownership = _release_app_ownership

--- The start check's own probe, so a refusal at a click names the same
--- component as the notice at start.
--- @return string|nil The missing component, nil when lgi and WebKitGTK 4.1 load.
local function probe_missing_component()
	return require("core.ui.engine.gui_stack").windows_missing()
end
local _missing_component_probe = probe_missing_component

--- Replaces the missing-component probe; tests only (nil restores it).
--- @param probe function|nil Returns the missing component name, or nil.
function M._set_missing_component_probe_for_test(probe)
	_missing_component_probe = probe or probe_missing_component
end

-- The tray's reason for each component a window can lack.
local UNAVAILABLE_REASON_KEYS = {
	[require("core.ui.engine.gui_stack").LGI_COMPONENT] = "platform_reason.windows_need_lgi",
	[require("core.ui.engine.gui_stack").WEBKIT_COMPONENT] = "platform_reason.windows_need_webkit",
}

--- The page each tray command opens, by manifest command id. A row whose page
--- cannot open is drawn greyed with the missing component's reason; the
--- webview manager tests hold every page here to a registered one.
M.TRAY_COMMAND_PAGES = {
	about_changelog = "changelog",
	config_folder = "paths_editor",
	edit_nav_layer = "layout_editor_window",
	ergopti_studio = "layout_editor_window",
	hotstrings_config_window = "hotstrings_config_window", -- config-key-literal-ok: the page directory, named like its row
	layout_manager = "layout_manager", -- config-key-literal-ok: the page directory, named like its row
	llm_model_selector = "model_browser",
	personal_hotstring_open_editor = "hotstring_editor",
	personal_hotstring_import = "hotstring_editor",
	setup_wizard = "onboarding",
	show_apps = "metrics_apps",
	show_typing = "metrics_typing",
	[require("settings.engine.keys").COMMAND.TYPING_TRAINER] = "ergotype",
	[require("settings.engine.keys").COMMAND.HOTSTRING_PALETTE_OPEN] = "hotstring_palette",
	[require("settings.engine.keys").COMMAND.SHORTCUT_SEQUENCES_OPEN] = "shortcut_sequences_editor",
}

--- Why a page cannot open now: nil while windows can open, or when its bridge
--- delivers it without one (on_window_unavailable: the diagnostics, the layout
--- manager), else the locale key of the reason naming the missing component.
--- @param app_name string The shared UI app directory name.
--- @return string|nil reason_key
function M.page_unavailable_reason(app_name)
	local missing = require("core.ui.engine.gui_stack").recorded_windows_missing()
	if missing == nil then return nil end
	local handler = _load_handler(app_name)
	if type(handler) == "table" and type(handler.on_window_unavailable) == "function" then return nil end
	return UNAVAILABLE_REASON_KEYS[missing]
end

--- The reason a tray command cannot run now: its page's, when it opens one.
--- @param command_id string A manifest command id.
--- @return string|nil reason_key
function M.command_unavailable_reason(command_id)
	local page = M.TRAY_COMMAND_PAGES[command_id]
	if page == nil then return nil end
	return M.page_unavailable_reason(page)
end

--- Tells the user, in their language, that a window needs a missing component.
--- @param app_name string The refused page.
--- @param component string The missing component (a product name, untranslated).
--- @return boolean admitted Whether the notification was handed to the desktop.
local function notify_missing_component(app_name, component)
	local loaded, admitted = pcall(function()
		-- M._app_title is read at call time: its local is declared further down
		local title = M._app_title(app_name)
		local body = require("core.i18n.engine.i18n").get("notify.window_unavailable")
			:gsub("{1}", function() return title end)
			:gsub("{2}", function() return component end)
		return require("platform.focus.application_notifier").send(body, { title = title, level = "warning" })
	end)
	if not loaded then
		Logger.error(LOG, "show(): the missing-component notice for '%s' failed: %s", app_name, tostring(admitted))
	end
	return loaded and admitted == true
end

--- Tells the user, in their language, that a window could not open although
--- its components are present, and where the cause is named.
--- @param app_name string The refused page.
--- @return boolean admitted Whether the notification was handed to the desktop.
local function notify_window_failed(app_name)
	local loaded, admitted = pcall(function()
		local title = M._app_title(app_name)
		local body = require("core.i18n.engine.i18n").get("notify.window_failed")
			:gsub("{1}", function() return title end)
		return require("platform.focus.application_notifier").send(body, { title = title, level = "warning" })
	end)
	if not loaded then
		Logger.error(LOG, "show(): the window failure notice for '%s' failed: %s", app_name, tostring(admitted))
	end
	return loaded and admitted == true
end

--- Hands a page the native window refused to its windowless delivery. A page's
--- bridge may declare on_window_unavailable(info) and answer true once it
--- delivered its content another way (a file in the browser, a dialog); every
--- other page is explained by a notice naming the missing component. The
--- diagnostics must never depend on the component they diagnose, and the raw
--- refusal the error notice used to show told the user nothing to act on.
--- @param app_name string The refused page.
--- @param handler table Its bridge handler.
--- @param active_locale string The locale the page would have opened in.
--- @param detail string Why the native window was refused.
--- @return boolean answered Whether the user received the content or an explanation.
local function deliver_without_window(app_name, handler, active_locale, detail)
	local probed, missing = pcall(_missing_component_probe)
	if not probed then
		Logger.error(LOG, "show(): the desktop component probe raised for '%s': %s", app_name, tostring(missing))
		missing = nil
	end
	if type(missing) ~= "string" or missing == "" then missing = nil end
	if type(handler.on_window_unavailable) == "function" then
		local called, delivered = xpcall(handler.on_window_unavailable, debug.traceback,
			{ app_name = app_name, component = missing, locale = active_locale, detail = detail })
		if not called then
			Logger.error(LOG, "show(): the windowless delivery of '%s' raised: %s", app_name, tostring(delivered))
		elseif delivered == true then
			Logger.warn(LOG, "show(): '%s' has no native window (%s); its bridge delivered it without one.",
				app_name, missing and ("missing " .. missing) or detail)
			return true
		end
	end
	if missing then
		Logger.warn(LOG, "show(): '%s' cannot open: windows need %s, which this system does not provide.",
			app_name, missing)
		notify_missing_component(app_name, missing)
		return true
	end
	-- Both components load and the window still did not open (a display the
	-- toolkit refused, a page that failed to build): a translated notice, as
	-- every other refusal gets, and a WARN carrying the native detail. The
	-- ERROR this logged opened the error window with an English line.
	Logger.warn(LOG, "show(): the native window for '%s' could not open (%s).", app_name, detail)
	notify_window_failed(app_name)
	return true
end

--- Builds the HTML a window loads for a shared UI app, with the page's
--- strings: active locale over English over French, so a key the active
--- locale lacks reads as English, not as a key. show() and the WebKitGTK
--- page-error harness (tests/hardware/run_page_errors.lua) both build
--- through here: that harness is the only place a real engine parses these
--- pages, and its own copy of this build had lost the seeded strings.
--- @param app_name string The shared UI app directory name.
--- @param active_locale string Locale code the page boots with.
--- @return string html Complete HTML, or an error page from the builder.
function M.build_page_html(app_name, active_locale)
	if type(app_name) ~= "string" or app_name == "" then
		error("build_page_html(): app_name must be a nonempty string", 2)
	end
	if type(active_locale) ~= "string" or active_locale == "" then
		error("build_page_html(): active_locale must be a nonempty string", 2)
	end
	local root = _driver_root()
	local ok_catalogue, catalogue = pcall(function() return require("core.i18n.engine.locale").catalogue() end)
	if not ok_catalogue or type(catalogue) ~= "table" or next(catalogue) == nil then
		Logger.error(LOG, "build_page_html(): '%s' opens without its strings: the locale catalogue is unavailable (%s).",
			app_name, tostring(catalogue))
		catalogue = nil
	end
	return webkit_host.build_app_html(root, app_name, active_locale, catalogue)
end

--- Opens a webview window for the given shared UI app.
--- If the window already exists, brings it to front instead of creating a new one.
--- @param app_name string The shared UI app directory name (e.g. "action_picker").
--- @param active_locale string|nil Locale code (default: the interface's).
--- @return boolean true if the window was opened or brought to front.
function M.show(app_name, active_locale, contextual_receipt)
	if not contextual_title_live(app_name, contextual_receipt) then return false end
	if _shutting_down then return false end
	if type(app_name) ~= "string" or app_name == "" then
		Logger.error(LOG, "show(): app_name is required.")
		return false
	end
	-- No caller passes a locale, and the page builder fell back to French: every
	-- window was French whatever language the tray was set to.
	if type(active_locale) ~= "string" or active_locale == "" then
		local ok, I18n = pcall(require, "core.i18n.engine.i18n")
		active_locale = ok and type(I18n.get_locale) == "function" and I18n.get_locale() or nil
		if type(active_locale) ~= "string" or active_locale == "" then
			active_locale = require("core.text.engine.identifiers").locales.system_fallback
		end
	end

	if not contextual_title_live(app_name, contextual_receipt) then return false end

	-- If window already exists, bring to front.
	if _windows[app_name] then
		local previous = _windows[app_name]
		if previous.acquiring or previous.closing then return false end
		if previous.failed or previous.debt then
			if M.hide(app_name, previous.epoch) ~= true then return false end
			-- Final document close may have admitted a fresh page after native ACKs.
			local replacement = _windows[app_name]
			if replacement then
				if replacement.acquiring or replacement.closing or replacement.failed or replacement.debt then return false end
				return M.bring_to_front(app_name) == true and _windows[app_name] == replacement
			end
		else
			Logger.debug(LOG, "Window '%s' already open — bringing to front.", app_name)
			return M.bring_to_front(app_name) == true
		end
	end

	local html = M.build_page_html(app_name, active_locale)
	if not html or html == "" then
		Logger.error(LOG, "show(): failed to build HTML for '%s'.", app_name)
		return false
	end

	-- Load and verify the page's sole bridge before exposing a window.
	local handler = _load_handler(app_name)
	local expected_bridge = webkit_host.bridge_for_app(app_name)
	if not expected_bridge or not handler or handler.bridge_name ~= expected_bridge then
		Logger.error(LOG, "show(): app '%s' has no valid owned bridge.", app_name)
		return false
	end

	if not contextual_title_live(app_name, contextual_receipt) then return false end

	-- Pin the input owner for this page even if a later daemon-state copy replaces it.
	local gate = _daemon_state.input_capture_gate
	local gate_owner = { gate = gate, release = type(gate) == "table" and gate.release or nil }
	-- Store window state.
	_next_window_epoch = _next_window_epoch + 1
	_windows[app_name] = {
		html    = html,
		handler = handler,
		visible = false,
		epoch   = _next_window_epoch,
		opened_ms = Monotonic.now_ms(), acquiring = true, gate_owner = gate_owner,
	}

	local owned = _windows[app_name]
	if type(handler.on_window_acquiring) == "function" then
		local called, accepted = pcall(handler.on_window_acquiring, owned.epoch)
		if not called or accepted ~= true then
			owned.acquiring, owned.failed = false, true
			M.hide(app_name, owned.epoch)
			return false
		end
	end

	-- A logical page context is only provisional until the native owner exists.
	-- Returning success in headless/pure-Lua mode made tray actions look healthy
	-- while displaying nothing, and left is_visible() reporting a fictional
	-- window. The exported creator is invoked unconditionally so unit tests can
	-- inject a native boundary without weakening the production contract.
	local creation_owner = _windows[app_name]
	local create_ok, created, create_err = xpcall(function()
		if not contextual_title_live(app_name, contextual_receipt) then return false end
		return M._create_gtk_window(app_name, html, handler, contextual_receipt)
	end, debug.traceback)
	owned.acquiring = false
	if not create_ok or created ~= true or owned.cancelled or _windows[app_name] ~= owned then
		-- A page closed or replaced while acquiring was withdrawn, not refused
		local withdrawn = owned.cancelled or _windows[app_name] ~= owned
		owned.failed = true
		if _windows[app_name] == owned then M.hide(app_name, owned.epoch) end
		local detail = create_ok and tostring(create_err or "the native creator declined") or tostring(created)
		if not withdrawn and not _shutting_down and contextual_title_live(app_name, contextual_receipt)
			and deliver_without_window(app_name, handler, active_locale, detail) then
			return false
		end
		Logger.error(LOG, "show(): native window acquisition refused for '%s'.", app_name)
		if DOCUMENT_APPS[app_name] then
			notify_document_refusal(function()
				return _next_window_epoch == creation_owner.epoch
					and (_windows[app_name] == nil or _windows[app_name] == creation_owner)
			end)
		end
		return false
	end
	if _windows[app_name] ~= creation_owner then return false end

	_windows[app_name].visible = true
	Logger.info(LOG, "Webview '%s' opened in %.0f ms.", app_name,
		Monotonic.now_ms() - _windows[app_name].opened_ms)
	return true
end

--- Closes a webview window by app name.
--- @param app_name string The app name.
--- @param expected_epoch number|nil Refuse to close a replacement page when set.
--- @return boolean true when the owned page was closed.
function M.hide(app_name, expected_epoch)
	local owned = _windows[app_name]
	if not owned or (expected_epoch ~= nil and owned.epoch ~= expected_epoch) then return false end
	if owned.acquiring then
		owned.cancelled = true
		local native = _gtk_windows[app_name]
		if native and native.epoch == owned.epoch then native.cancelled = true end
		return false
	end
	if owned.closing then return false end
	owned.closing = true
	local native = _gtk_windows[app_name]
	if native and native.epoch == owned.epoch then owned.document_entry = native.document_entry end
	if native then
		local called, retired = pcall(M._destroy_gtk_window, app_name, owned.epoch)
		if not called or retired ~= true then
			owned.closing, owned.debt = false, true
			return false
		end
	end
	if _release_app_ownership(app_name, owned.epoch, owned.gate_owner) ~= true or _windows[app_name] ~= owned then
		owned.closing, owned.debt = false, true
		return false
	end
	owned.closing = false
	_windows[app_name] = nil
	-- Only acknowledged native/input release permits timer-close reentry.
	retire_document_entry(owned.document_entry)
	local handler = owned.handler
	if type(handler) == "table" and type(handler.on_window_closed) == "function" then
		local ok, err = pcall(handler.on_window_closed, owned.epoch)
		if not ok then Logger.error(LOG, "The '%s' bridge refused its close notification.", app_name) end
	end
	Logger.info(LOG, "Webview '%s' closed after %.1f s open.", app_name,
		(Monotonic.now_ms() - (owned.opened_ms or Monotonic.now_ms())) / 1000)
	return true
end

--- Closes the page context that owns a GTK delete-event.
--- A stale callback returns false so GTK may destroy only its old native window
--- without closing a replacement page registered under the same application name.
--- @param app_name string The app name.
--- @param window_epoch number The page-context epoch captured by the callback.
--- @return boolean true when GTK must not destroy the owned window itself.
function M._handle_delete_event(app_name, window_epoch)
	local owned = _windows[app_name]
	if not owned or owned.epoch ~= window_epoch then return false end
	M.hide(app_name, window_epoch)
	-- A refused close retains native cleanup debt for retry. GTK's default
	-- handler would destroy the window behind that retained owner.
	return true
end

--- Brings an existing window to the front.
--- @param app_name string The app name.
--- @return boolean presented The exact page survived native presentation.
function M.bring_to_front(app_name)
	local owned = _windows[app_name]
	if not owned or not M.page_current(app_name, owned.epoch) then return false end
	if M._focus_gtk_window(app_name) ~= true then return false end
	-- GTK presentation can synchronously close the page or open a successor.
	if _windows[app_name] ~= owned or not M.page_current(app_name, owned.epoch) then return false end
	owned.visible = true
	Logger.debug(LOG, "Window '%s' brought to front.", app_name)
	return true
end

--- Returns true if a window is currently visible.
--- @param app_name string The app name.
--- @return boolean
function M.is_visible(app_name)
	return _windows[app_name] ~= nil and _windows[app_name].visible == true
end

--- True when the app's native window holds the keyboard focus (GTK is-active).
--- A failed lookup reads as not frontmost, so a toggle presents the window
--- rather than closing one the user may not see.
--- @param app_name string The app name.
--- @return boolean
function M.is_frontmost(app_name)
	return M.is_visible(app_name) and M._gtk_window_active(app_name) == true
end

--- Reads GTK's is-active flag of the app's native window (Linux only).
--- @param app_name string The app name.
--- @return boolean
function M._gtk_window_active(app_name)
	local wref = _gtk_windows[app_name]
	if not wref or not wref.window then return false end
	local ok, active = pcall(function() return wref.window.is_active end)
	return ok and active == true
end

--- Toggles one page window for the shared `open_*` window actions
--- (_shared/shortcuts/data/actions/actions.toml, group "UI"): closed opens and
--- focuses it, open but hidden or behind another window brings it to the
--- front, open and frontmost closes it. The window pool is the only state read.
--- @param app_name string The app name.
--- @param open_fn function|nil The page's own opener, when it is not show().
--- @return boolean committed The requested transition committed.
function M.toggle(app_name, open_fn)
	local owned = _windows[app_name]
	if owned == nil then
		Logger.debug(LOG, "Toggle '%s': closed, opening.", app_name)
		if open_fn ~= nil then return open_fn() == true end
		return M.show(app_name) == true
	end
	if not M.is_frontmost(app_name) then
		Logger.debug(LOG, "Toggle '%s': open but not frontmost, bringing to front.", app_name)
		return M.bring_to_front(app_name) == true
	end
	Logger.debug(LOG, "Toggle '%s': frontmost, closing.", app_name)
	return M.hide(app_name, owned.epoch) == true
end

--- Composes a native window title. The product name is added here only, so
--- callers pass a brand-less, already-translated label.
--- @param label string|nil Brand-less title.
--- @return string
function M.window_title(label)
	return WindowTitles.compose(label)
end

--- Retitles an open window, e.g. after a live language switch. WebKitGTK does
--- not mirror document.title onto the GtkWindow.
--- @param app_name string The app name.
--- @param label string Brand-less, already-translated title.
--- @return boolean true when the live window was retitled.
function M.set_title(app_name, label)
	local wref = _gtk_windows[app_name]
	if not wref or not wref.window then
		Logger.debug(LOG, "set_title: no live window for '%s'.", tostring(app_name))
		return false
	end
	local ok, err = pcall(function() wref.window:set_title(M.window_title(label)) end)
	if not ok then
		Logger.error(LOG, "set_title failed for '%s': %s.", tostring(app_name), tostring(err))
		return false
	end
	return true
end





-- =========================================
-- =========================================
-- ======= 4/ Daemon State Injection =======
-- =========================================
-- =========================================

--- Registers daemon state that bridge handlers can access to query/control
--- the running daemon.
--- @param state table { engine, keystats, config, llm, layout }
function M.set_daemon_state(state)
	_daemon_state = type(state) == "table" and state or {}
	Logger.debug(LOG, "Daemon state registered for bridge handlers.")
end

--- Returns the current daemon state (for bridge handler use).
--- @return table
function M.get_daemon_state()
	return _daemon_state
end





-- =========================================
-- =========================================
-- ======= 5/ JS→Lua Message Routing =======
-- =========================================
-- =========================================

--- Evaluates JavaScript inside an app's live webview — the host→page direction.
---
--- Everything else here is page→host: the page posts, a handler answers, and the
--- answer travels back on the same message. That is enough for a request/response
--- exchange and not enough for the one thing several shared pages need, which is
--- to be HANDED their data once they report ready. A bridge handler is given only
--- (payload, state), so without this it had no way to reach its own window and
--- the action picker rendered empty on Linux while looking wired from both ends.
---
--- Silent when the window is not open: a push into a webview that does not exist
--- is not an error, it is a page the user closed before it finished loading.
--- @param app_name string The shared UI app directory name (e.g. "action_picker").
--- @param js_code string JavaScript source to evaluate in the page.
--- @return boolean True when the call was handed to WebKit.
function M.eval_js(app_name, js_code)
	if DOCUMENT_APPS[app_name] then
		local lease = M.capture_document_owner(app_name)
		return lease ~= nil and M.eval_owned_js(app_name, lease, js_code)
	end
	if type(app_name) ~= "string" or type(js_code) ~= "string" or js_code == "" then
		Logger.warn(LOG, "eval_js: bad arguments (app=%s).", tostring(app_name))
		return false
	end
	local wref = _gtk_windows[app_name]
	if not wref or not wref.webview then
		Logger.debug(LOG, "eval_js: no live webview for '%s' — nothing to push to.", app_name)
		return false
	end
	local owned = _windows[app_name]
	local function current()
		return owned ~= nil and _windows[app_name] == owned and _gtk_windows[app_name] == wref
			and owned.epoch == wref.epoch and not owned.debt and not owned.failed
			and not owned.closing and not owned.cancelled and not wref.cancelled
			and not wref.retiring and not wref.settled and not wref.view_settled
			and wref.registration == true and wref.signal_id ~= nil
	end
	-- A failed close retains native resources for retry, never page admission.
	-- A live acquiring page still needs its synchronous ready response.
	if not current() then return false end
	local ok, err = pcall(function() wref.webview:run_javascript(js_code, nil, nil, nil) end)
	if not ok then
		Logger.error(LOG, "eval_js: run_javascript failed for '%s': %s", app_name, tostring(err))
		return false
	end
	if not current() then return false end
	Logger.debug(LOG, "eval_js: pushed %d char(s) to '%s'.", #js_code, app_name)
	return true
end

--- The apps that have a window, sorted.
--- @return string[]
function M.open_app_names()
	local seen, names = {}, {}
	for _, owners in ipairs({ _windows, _document_windows }) do
		for app_name in pairs(owners) do
			if not seen[app_name] then seen[app_name] = true; names[#names + 1] = app_name end
		end
	end
	table.sort(names)
	return names
end

--- Pushes the current reading choices into every open window, so a change
--- made in the Configuration menu or the setup wizard shows at once, the font
--- inlined as in the page's own head (core/ui/engine/webview/reading_preferences.lua).
--- @return number|nil reached Windows the script was handed to, nil on error.
--- @return string|nil error Why the chosen font cannot be inlined.
function M.push_reading_preferences()
	local Reading = require("core.ui.engine.webview.reading_preferences")
	local fonts_dir = webkit_host.resolve_ui_root(_driver_root()) .. "/fonts"
	local function read_bytes(path) return require("core.fs.engine.regular_file_reader").read_source(path) end
	local script, err = Reading.push_script(Reading.current(), fonts_dir, read_bytes)
	if script == nil then
		Logger.error(LOG, "The open windows keep their font: %s.", tostring(err))
		return nil, err
	end
	local reached = 0
	for _, app_name in ipairs(M.open_app_names()) do
		if M.eval_js(app_name, script) then reached = reached + 1 end
	end
	Logger.info(LOG, "The reading choices reached %d open window(s).", reached)
	return reached, nil
end

--- The live WebKit view for an app, or nil when it has no window.
---
--- Published for the hardware harness, which has to read a value BACK out of the
--- page: `eval_js` is fire-and-forget by design, and the only honest way to ask
--- "did that push change anything" is to query the DOM afterwards. Nothing in
--- the driver uses this — the daemon pushes and never reads.
--- @param app_name string
--- @return userdata|nil
function M.webview_for(app_name)
	local window = _gtk_windows[app_name]
	return window and window.webview or nil
end

--- Routes a JS message from host_bridge.js to the appropriate bridge handler.
--- Called by the GTK script-message-received callback or by tests.
--- @param app_name string The trusted window identity supplied by the native callback.
--- @param bridge_name string The bridge handler name (e.g. "action_picker_bridge").
--- @param payload any The message payload (string or table).
--- @param source_epoch number|nil Page-context epoch captured by the native callback.
--- @return any The handler's response, or nil.
function M.route_message(app_name, bridge_name, payload, source_epoch)
	local expected_bridge = webkit_host.bridge_for_app(app_name)
	if not expected_bridge or bridge_name ~= expected_bridge then
		Logger.warn(LOG, "Bridge '%s' is not owned by app '%s'.",
			tostring(bridge_name), tostring(app_name))
		return nil
	end
	local current_epoch = M.current_epoch(app_name)
	-- Native callbacks keep their captured epoch after public hide. No live
	-- epoch means their page has retired, rather than permission to reload it.
	if source_epoch ~= nil and source_epoch ~= current_epoch then
		Logger.debug(LOG, "Ignoring stale message for '%s' from epoch %s (current %s).",
			app_name, tostring(source_epoch), tostring(current_epoch))
		return nil
	end

	local owned = _windows[app_name]
	if owned and not gate_owner_current(owned.gate_owner) then return nil end
	-- Cleanup debt retains resource ownership, never permission to mutate settings.
	-- Initial ready messages remain admitted while a live page is acquiring.
	if source_epoch ~= nil and owned and (owned.debt or owned.failed or owned.closing or owned.cancelled) then return nil end
	local handler = owned and owned.handler or _load_handler(app_name)
	if not handler or handler.bridge_name ~= expected_bridge
		or type(handler.on_message) ~= "function" then
		Logger.warn(LOG, "Owned handler for '%s' is unavailable or mismatched.", app_name)
		return nil
	end

	local document_owner = nil
	if DOCUMENT_APPS[app_name] then
		local entry = _document_windows[app_name]
		if not entry or not entry.owner or source_epoch ~= entry.epoch then return nil end
		if type(payload) ~= "table" then return nil end
		if payload.__ergopti_document_ack ~= nil then
			entry.owner.ack(payload.__ergopti_document_ack)
			return nil
		end
		document_owner = entry.owner.admit(payload.__ergopti_document, payload.payload)
		if not document_owner or _document_windows[app_name] ~= entry then return nil end
		payload = payload.payload
	end
	local routed_epoch = source_epoch or M.current_epoch(app_name)
	local context = {
		app_name = app_name,
		epoch = routed_epoch,
		document_owner = document_owner,
	}
	context.close_owned_window = function()
		if document_owner and not M.document_owner_current(document_owner) then return false end
		if routed_epoch ~= nil and M.current_epoch(app_name) ~= routed_epoch then return false end
		M.hide(app_name)
		return M.is_visible(app_name) ~= true
	end
	local ok, result = pcall(handler.on_message, payload, _daemon_state, context)
	if not ok then
		Logger.error(LOG, "Bridge '%s' handler raised; details withheld.", bridge_name)
		return nil
	end

	if document_owner and not M.document_owner_current(document_owner) then return nil end
	return result, document_owner
end


-- =========================================
-- =========================================
-- ======= 6/ GTK-specific Helpers =========
-- =========================================
-- =========================================

--- Converts a JSCore.Value to a Lua value (handles string, number, boolean, object).
--- @param js_value any JSCore.Value from js_result:get_js_value().
--- @return any Lua value.
local function _js_value_to_lua(js_value)
	if not js_value then return nil end
	local ok, result = pcall(function()
		if js_value:is_string() then
			return js_value:to_string()
		elseif js_value:is_number() then
			return js_value:to_double()
		elseif js_value:is_boolean() then
			return js_value:to_boolean()
		elseif js_value:is_null() or js_value:is_undefined() then
			return nil
		elseif js_value:is_object() then
			-- Try JSON.stringify round-trip for objects.
			local json_str = js_value:to_json(0)
			if json_str and json_str ~= "" then
				local parsed = Json.decode(json_str)
				if parsed ~= nil then return parsed end
				Logger.warn(LOG, "A page message could not be decoded as JSON — dropped.")
			end
			return nil
		end
		return js_value:to_string()  -- fallback
	end)
	if ok then return result end
	return nil
end

--- Sends a Lua value back to JavaScript via webview:run_javascript().
--- Uses a callback on window.__hostBridgeResponse if the JS side defines one.
--- The string is base64-encoded to avoid escaping issues with quotes/newlines.
--- @param webview WebKit2.WebView The target webview.
--- @param bridge_name string The bridge handler name.
--- @param value any Lua value to send (converted to JSON then base64).
local function _send_response_to_js(webview, bridge_name, value, app_name, document_owner)
	if not webview or value == nil then return end
	-- Encode the value as JSON, then base64 to avoid any escaping hazards.
	local json_str = Json.encode(value)
	if not json_str then return end
	local b64 = require("core.lifecycle.engine.compat.base64")
	local encoded = b64 and b64.encode(json_str) or json_str:gsub("[^%w]", function(c)
		return string.format("%%%02X", c:byte())
	end)
	local use_b64 = (b64 ~= nil)
	local js_code = string.format(
		[[if(window.__hostBridgeResponse)window.__hostBridgeResponse('%s',%s,'%s')]],
		bridge_name, use_b64 and "true" or "false", encoded:gsub("'", "\\'")
	)
	if document_owner then
		M.eval_owned_js(app_name, document_owner, js_code)
	else
		pcall(function() webview:run_javascript(js_code, nil, nil, nil) end)
	end
end

-- Where the next window of an app opens (`M.set_placement`).
local _placements = {}

--- Opens the next window of an app at its smallest size where `place` says, instead of
--- centred at its usual size. Nil gives the app its usual opening back.
--- @param app_name string
--- @param place function|nil ({ w, h }) -> { x, y }|nil
function M.set_placement(app_name, place) _placements[app_name] = place end

--- Reads per-app geometry from _shared/ui/apps.manifest.json.
--- @param app_name string The app directory name.
--- @return table { width, height, min_width, min_height, maximized }
local function _read_app_geometry(app_name)
	local defaults = { width = 800, height = 600, min_width = 400, min_height = 300 }
	-- One resolver, no "try the other depth" dance. The alternate path this used
	-- to fall back to was simply wrong; keeping both meant the correct one was
	-- indistinguishable from a lucky guess.
	local ok_paths, Paths = pcall(require, "core.fs.engine.paths")
	local manifest_path = ok_paths and Paths.shared("ui/apps.manifest.json") or nil
	local raw = manifest_path and require("core.fs.engine.regular_file_reader").read_source(manifest_path) or nil
	if not raw or raw == "" then return defaults end
	local decoded, manifest = pcall(Json.decode, raw)
	if not decoded or type(manifest) ~= "table" or type(manifest.apps) ~= "table" then return defaults end
	local app = manifest.apps[app_name]
	if app then
		return {
			width      = app.width      or defaults.width,
			height     = app.height     or defaults.height,
			min_width  = app.min_width  or defaults.min_width,
			min_height = app.min_height or defaults.min_height,
			maximized  = app.maximized == true,
		}
	end
	return defaults
end

--- Builds a human-readable window title from the app directory name.
--- @param app_name string The app directory name.
--- @return string

local function _app_title(app_name)
	local key = assert(WindowTitles.key_for_app(app_name), "Unknown shared UI app: " .. tostring(app_name))
	return require("core.i18n.engine.i18n").get(key)
end
M._app_title = _app_title

--- Composes a manifest app's native caption: its translated name, branded once.
--- @param app_name string The app directory name.
--- @return string
function M.app_caption(app_name)
	return M.window_title(_app_title(app_name))
end


-- =========================================
-- ======= 7/ GTK Window Operations ========
-- =========================================
-- =========================================

--- Installs the exact child's terminal signal before any destruction attempt.
--- Refused installation retains the live child for an owned retry.
--- @return boolean observed
local function observe_child(attempt, app_name, window_epoch)
	if attempt.view_observed then return true end
	local called = pcall(function()
		attempt.webview.on_destroy = function()
			attempt.view_settled = true
			retire_document(app_name, window_epoch, attempt.webview, true)
			if attempt.retiring then return end
			attempt.cancelled = true
			local owned = _windows[app_name]
			if owned and owned.epoch == window_epoch then
				owned.cancelled = true
				if not owned.acquiring and not owned.closing then M.hide(app_name, window_epoch) end
			elseif not attempt.acquiring then M._destroy_gtk_window(app_name, window_epoch) end
		end
	end)
	if called then attempt.view_observed = true end
	return called
end

--- Creates a GTK WebKit2 window (Linux only, requires lgi).
---
--- Lifecycle: GTK window is created on demand via show(), tracked in _gtk_windows
--- for focus/destroy operations. The window is NOT a child of the daemon — it runs
--- its own GTK event loop iteration via GLib.idle_add or is driven by the daemon's
--- luv event loop when available.
---
--- @param app_name string The app name.
--- @param html string The HTML string to load.
--- @param handler table|nil The bridge handler module.
--- @return boolean true only after the native window is tracked.
--- @return string|nil error_message Exact refusal reason.
function M._create_gtk_window(app_name, html, handler, contextual_receipt)
	if not contextual_title_live(app_name, contextual_receipt) then return false, "page title admission refused" end
	if not _gtk_available or not _lgi then return false, "GTK/WebKit unavailable" end
	if _gtk_windows[app_name] then return false, "native acquisition already owned" end
	local window_epoch = M.current_epoch(app_name) or 0
	local logical = _windows[app_name]
	local gate = _daemon_state.input_capture_gate
	local gate_owner = logical and logical.gate_owner or { gate = gate, release = type(gate) == "table" and gate.release or nil }
	local attempt = { epoch = window_epoch, acquiring = true, gate_owner = gate_owner }
	_gtk_windows[app_name] = attempt
	local called, created, detail = pcall(function()

		local Gtk     = _lgi.Gtk
		local WebKit2 = _lgi.WebKit2
		local GLib    = _lgi.GLib

		SystemAppearance.poll()
		-- Read geometry from the single-source manifest.
		local geometry = _read_app_geometry(app_name)
		local place, position = _placements[app_name], nil
		if place then
			geometry.width, geometry.height = geometry.min_width, geometry.min_height
			position = place({ w = geometry.width, h = geometry.height })
		end

		if not contextual_title_live(app_name, contextual_receipt) then return false, "page title admission refused" end

		-- Contextual content never changes this generic native app caption.
		local caption = M.app_caption(app_name)
		if not contextual_title_live(app_name, contextual_receipt) then return false, "page title admission refused" end

		-- ── Create the GTK window ──
		local window = Gtk.Window({
			title            = caption,
			default_width    = geometry.width,
			default_height   = geometry.height,
			window_position  = position and Gtk.WindowPosition.NONE or Gtk.WindowPosition.CENTER,
			type             = Gtk.WindowType.TOPLEVEL,
			-- A window that can appear while the user types must not take the keyboard
			focus_on_map     = not UNFOCUSED_APPS[app_name],
		})

		attempt.window = window
		if window == nil or window == false or attempt.cancelled
			or not contextual_title_live(app_name, contextual_receipt) then return false, "native acquisition revoked" end

		if position then window:move(math.floor(position.x), math.floor(position.y)) end

		-- Ctrl+Shift+R opens the bug report from any of our windows: the daemon
		-- installs the handler, which itself opens a window here.
		local ok_keys, keys_err = pcall(function()
			window.on_key_press_event = function(_, event)
				return M.own_window_key ~= nil and M.own_window_key(event)
			end
		end)
		if not ok_keys then
			Logger.warn(LOG, "The bug report shortcut is unavailable in '%s': %s.", app_name, tostring(keys_err))
		end

		-- Set minimum size if supported.
		local ok_size, size_err = pcall(function()
			window:set_size_request(geometry.min_width, geometry.min_height)
		end)
		if not ok_size then
			Logger.warn(LOG, "Minimum size not applied to '%s': %s.", app_name, tostring(size_err))
		end

		-- A manifest « maximized » app fills the work area and keeps its title bar
		-- and buttons; its default size is the size it restores to.
		if geometry.maximized then
			local ok_max, max_err = pcall(function() window:maximize() end)
			if not ok_max then
				Logger.warn(LOG, "Maximize not applied to '%s': %s.", app_name, tostring(max_err))
			end
		end

		-- Register only the capability owned by this page. A UserContentManager is
		-- page-local, so there is no reason to expose any foreign handler name.
		local ucm = WebKit2.UserContentManager()
		attempt.ucm = ucm
		local bridge_name = webkit_host.bridge_for_app(app_name)
		if not bridge_name or not handler or handler.bridge_name ~= bridge_name then
			Logger.error(LOG, "Cannot create '%s': owned bridge is unavailable.", app_name)
			return false, "owned bridge unavailable"
		end
		local registered, accepted = pcall(function()
			return ucm:register_script_message_handler(bridge_name)
		end)
		if not registered or accepted ~= true then
			Logger.error(LOG, "Cannot create '%s': bridge registration failed.", app_name)
			return false, "bridge registration failed"
		end

		attempt.registration, attempt.bridge_name = true, bridge_name
		-- Detailed connect retains the exact native handler ID for its inverse.
		-- Assignment connects the same signal but drops this physical capability.
		local function handle_script_message(js_result)
			local js_value = js_result:get_js_value()
			local payload = _js_value_to_lua(js_value)
			local response, document_owner = M.route_message(app_name, bridge_name, payload, window_epoch)
			if response ~= nil and _gtk_windows[app_name] == attempt and not attempt.cancelled
				and M.current_epoch(app_name) == window_epoch and attempt.webview then
				_send_response_to_js(attempt.webview, bridge_name, response, app_name, document_owner)
			end
		end

		local ok_sig, signal_id = pcall(function()
			return ucm.on_script_message_received:connect(function(_manager, js_result)
				local ok_handle, handle_err = pcall(handle_script_message, js_result)
				if not ok_handle then
					Logger.error(LOG, "Message from '%s' could not be handled: %s.", app_name, tostring(handle_err))
				end
			end, bridge_name)
		end)
		if not ok_sig or type(signal_id) ~= "number" or signal_id <= 0 then
			Logger.error(LOG, "Cannot create '%s': its page message receiver refused.", app_name)
			return false, "bridge signal connection failed"
		end

		attempt.signal_id = signal_id
		-- ── Create the WebView ──
		local webview = WebKit2.WebView({
			user_content_manager = ucm,
			visible              = true,
		})

		attempt.webview = webview
		if webview == nil or webview == false then return false, "native acquisition revoked" end
		SystemAppearance.paint_canvas(_lgi, webview)
		if observe_child(attempt, app_name, window_epoch) ~= true then return false, "native child observer refused" end
		if attempt.cancelled then return false, "native acquisition revoked" end

		local document_entry = nil
		if DOCUMENT_APPS[app_name] then
			local previous_document = _document_windows[app_name]
			if previous_document then retire_document_entry(previous_document) end
			if M.current_epoch(app_name) ~= window_epoch or _document_windows[app_name] ~= nil then
				return false, "document window replaced during initialization"
			end
			document_entry = { app_name = app_name, bridge = bridge_name, epoch = window_epoch, view = webview, window = window }
			attempt.document_entry = document_entry
			_document_windows[app_name] = document_entry
			local loaded, err = pcall(function()
				local Lease = require("core.ui.engine.webview.document_lease")
				local Deadline = require("core.network.engine.managed_http_deadline")
				local Timings = require("core.timing.engine.timings")
				assert(Monotonic.has_hires(), "document admission requires an actual monotonic clock")
				local function native_current()
					local native = _gtk_windows[app_name]
					return _document_windows[app_name] == document_entry and M.current_epoch(app_name) == window_epoch
						and native == attempt and not attempt.cancelled and not attempt.settled and not attempt.retiring
						and native.epoch == window_epoch and native.webview == webview and native.window == window
				end
				local function evaluate(name, generation, token, page_nonce)
					local arguments = Json.encode({ bridge_name, generation, token, page_nonce })
					if not native_current() or type(arguments) ~= "string" then return false end
					webview:run_javascript("if(typeof " .. name .. "==='function')" .. name .. ".apply(null," .. arguments .. ");", nil, nil, nil)
					return native_current()
				end
				document_entry.owner = Lease.new({
					timeout_ms = Timings.ms("ui", "document_initialization_ack_timeout_ms"), uri = "file:///",
					clock = Monotonic.now_ms, current = native_current,
					on_refused = function(record, reason)
						Logger.error(LOG, "Managed document initialization refused for '%s' (%s).", app_name, reason)
						notify_document_refusal(function()
							return native_current() and document_entry.owner ~= nil
								and document_entry.owner.refusal_current(record) == true
						end)
					end,
					-- LGI exposes WebKit's is-loading property as a boolean, not a callable.
					read_document = function() return webview:get_uri(), webview.is_loading end,
					nonce = webkit_host.native_nonce, deadline = Deadline.start,
					read_nonce = function(done)
						if not native_current() then return false end
						local code = "typeof getLinuxDocumentNonce==='function'?getLinuxDocumentNonce(" .. Json.encode(bridge_name) .. "):null"
						webview:run_javascript(code, nil, function(_, result)
							-- The ledger's callback captures exact load generation. Native result
							-- reads may reenter; it validates that captured owner again afterward.
							if not native_current() then return end
							local ok, value = pcall(function() return _js_value_to_lua(webview:run_javascript_finish(result):get_js_value()) end)
							if native_current() then done(ok and value or nil) end
						end)
						return native_current()
					end,
					challenge = function(generation, token, page_nonce)
						return evaluate("initializeLinuxDocumentBridge", generation, token, page_nonce)
					end,
					confirm = function(generation, token, page_nonce)
						return evaluate("confirmLinuxDocumentBridge", generation, token, page_nonce)
					end,
				})
			end)
			if not loaded or _document_windows[app_name] ~= document_entry or M.current_epoch(app_name) ~= window_epoch then
				retire_document_entry(document_entry, true)
				Logger.error(LOG, "Managed document admission unavailable: %s", tostring(err))
				return false, "document admission unavailable"
			end
		end

		-- Load the inline HTML with an explicit base URI.
		--
		-- It was nil, and the comment called that "no file:// origin" as though the
		-- absence were the point. A nil base makes WebKit treat the document as
		-- about:blank with a unique opaque origin, and that is the only difference
		-- between this path and the one in tests/hardware/run_page_errors.lua — which
		-- builds the SAME html, loads it with "file:///", and finds window.setData
		-- defined and no exception raised. Through this path it was undefined, so the
		-- host's `if(window.setData)` guard discarded every push and the settings
		-- window drew nothing.
		--
		-- Everything is inlined by build_injected_html, so nothing is ever fetched
		-- relative to this URI. It exists to give the document an ordinary origin
		-- rather than an opaque one.
		-- The page load is the slow half of opening a window and the half a blank
		-- window points at, so its completion is logged with its duration.
		local load_started_ms = Monotonic.now_ms()
		local ok_load_signal, load_signal_err = pcall(function()
			webview.on_load_changed = function(_view, event)
				if document_entry and document_entry.owner and not document_entry.retired
					and _document_windows[app_name] == document_entry and _gtk_windows[app_name] == attempt
					and not attempt.cancelled and not attempt.settled and not attempt.retiring then
					if event == "STARTED" or event == WebKit2.LoadEvent.STARTED then document_entry.owner.start_load() end
					if event == "FINISHED" or event == WebKit2.LoadEvent.FINISHED then document_entry.owner.finished_load() end
				end
				if event == "FINISHED" or event == WebKit2.LoadEvent.FINISHED then
					Logger.info(LOG, "Webview '%s' page loaded in %.0f ms.", app_name,
						Monotonic.now_ms() - load_started_ms)
				end
			end
		end)
		if not ok_load_signal then
			Logger.warn(LOG, "Load-completion signal unavailable for '%s': %s.", app_name,
				tostring(load_signal_err))
		end
		if not ok_load_signal and document_entry then
			retire_document_entry(document_entry, true)
			return false, "document admission unavailable"
		end
		webview:load_html(html, "file:///")

		-- ── Window lifecycle: close → destroy the page context ──
		window.on_destroy = function()
			attempt.settled = true
			retire_document_entry(document_entry, true)
			local owned = _windows[app_name]
			if owned and owned.epoch == window_epoch then
				if owned.acquiring then owned.cancelled, attempt.cancelled = true, true
				elseif not owned.closing then M.hide(app_name, window_epoch) end
			elseif _gtk_windows[app_name] == attempt and not attempt.retiring then
				if attempt.acquiring then attempt.cancelled = true
				elseif M._destroy_gtk_window(app_name, window_epoch) == true and not document_entry then
					_release_app_ownership(app_name, window_epoch, attempt.gate_owner)
				end
			end
		end

		window.on_delete_event = function()
			Logger.debug(LOG, "GTK window '%s' delete-event — closing page context.", app_name)
			return M._handle_delete_event(app_name, window_epoch)
		end

		-- A renderer crash retires the complete exact page, including ordinary
		-- windows. Keeping its registry entry would refocus a dead view on retry.
		pcall(function()
			webview.on_web_process_terminated = function()
				-- Process death does not acknowledge view/signal/window cleanup.
				retire_document_entry(document_entry, true)
				attempt.cancelled = true
				local owned = _windows[app_name]
				if owned and owned.epoch == window_epoch then
					owned.cancelled = true
					if not owned.acquiring and not owned.closing then M.hide(app_name, window_epoch) end
				elseif not attempt.acquiring and not attempt.retiring then
					M._destroy_gtk_window(app_name, window_epoch)
				end
				-- Ergopti's own restart or shutdown ends the web processes with
				-- the daemon (systemd stops the unit's whole cgroup, often before
				-- this process handles its own TERM): that is no renderer crash.
				if own_stop_in_progress() then
					Logger.info(LOG, "WebKit process for '%s' ended with Ergopti's own stop.", app_name)
				else
					Logger.error(LOG, "WebKit process for '%s' terminated.", app_name)
				end
			end
		end)

		-- ── Assemble and show ──
		window:add(webview)
		M._present_gtk_window(window, not UNFOCUSED_APPS[app_name])

		-- ── Track native references ──
		if attempt.cancelled or attempt.settled or _gtk_windows[app_name] ~= attempt then
			return false, "native acquisition revoked"
		end

		Logger.success(LOG, "GTK window '%s' created (%dx%d).", app_name, geometry.width, geometry.height)

		-- All WebViews share one GTK context. Per-window handlers survive a close
		-- in the event loop, so reopening a page accumulated an unbounded number
		-- of dispatches and document polls on each keyboard tick.
		if not _gtk_pump_registered then
			local ok_pump = pcall(function()
				local event_loop = require("core.events.loop")
				assert(type(event_loop.add_idle_handler) == "function", "GTK event pump unavailable")
				local accepted = event_loop.add_idle_handler(function()
					poll_documents()
					SystemAppearance.poll()
					-- An open window paints and answers on this cadence; without
					-- one the loop may sleep longer.
					if next(_gtk_windows) == nil then
						return next(_document_windows) ~= nil or next(_document_debts) ~= nil
					end
					local ctx = GLib.MainContext.default()
					if ctx then ctx:iteration(false) end
				end)
				assert(accepted ~= false, "GTK event pump refused")
			end)
			if not ok_pump then
				-- A mapped window without event-loop integration cannot be used.
				Logger.error(LOG, "GTK event pump could not be attached for '%s'.", app_name)
				return false, "GTK event pump unavailable"
			end
			_gtk_pump_registered = true
		end
		return true
	end)
	attempt.acquiring = false
	if not called or created ~= true then retire_document_entry(attempt.document_entry, true) end
	if not attempt.window and _gtk_windows[app_name] == attempt then _gtk_windows[app_name] = nil end
	if not called then return false, "native construction refused" end
	return created == true, detail
end

--- Destroys a GTK window (Linux only).
--- @param app_name string The app name.
--- @param expected_epoch number|nil Refuse to destroy a replacement window when set.
--- @return boolean true when a native window was destroyed.
function M._destroy_gtk_window(app_name, expected_epoch)
	local wref = _gtk_windows[app_name]
	if not wref or (expected_epoch ~= nil and wref.epoch ~= expected_epoch) then return false end
	if wref.acquiring then wref.cancelled = true; return false end
	if wref.retiring then return false end
	wref.retiring = true
	local logical = _windows[app_name]
	if logical and logical.epoch == wref.epoch then logical.document_entry = wref.document_entry end
	local close_without_page = wref.document_entry and (not logical or logical.epoch ~= wref.epoch)
	local called, retired = pcall(function()
		retire_document(app_name, wref.epoch, wref.webview, true)
		if wref.webview and not wref.view_settled then
			if observe_child(wref, app_name, wref.epoch) ~= true then return false end
			local removed, accepted = pcall(function() return wref.webview:destroy() end)
			if not removed or accepted == false or not wref.view_settled then return false end
		end
		if wref.signal_id then
			local GObject = _lgi.GObject
			local detached, accepted = pcall(GObject.signal_handler_disconnect, wref.ucm, wref.signal_id)
			if not detached or accepted == false then return false end
			local checked, connected = pcall(GObject.signal_handler_is_connected, wref.ucm, wref.signal_id)
			if not checked or connected ~= false then return false end
			wref.signal_id = nil
		end
		if wref.registration then
			local removed, accepted = pcall(function() return wref.ucm:unregister_script_message_handler(wref.bridge_name) end)
			if not removed or accepted == false then return false end
			wref.registration = false
		end
		if not wref.settled and wref.window then
			local removed, accepted = pcall(function() return wref.window:destroy() end)
			if not removed or accepted == false then return false end
			wref.settled = true
		end
		if close_without_page and _release_app_ownership(app_name, wref.epoch, wref.gate_owner) ~= true then return false end
		return true
	end)
	wref.retiring = false
	if not called or retired ~= true or _gtk_windows[app_name] ~= wref then
		Logger.error(LOG, "Native GTK page retirement refused for '%s'; exact capabilities retained.", app_name)
		return false
	end
	_gtk_windows[app_name] = nil
	if close_without_page then retire_document_entry(wref.document_entry) end
	Logger.debug(LOG, "GTK window '%s' destroyed.", app_name)
	return true
end

--- Presents a native window, the driver's one "present window" step for a
--- window that opens or is requested again: maps it, then raises and focuses
--- it with present() unless it must leave the keyboard where the user types.
--- It never sets keep-above or a floating type hint: an Ergopti window is
--- focused, never kept above the windows the user opens afterwards.
---
--- On Wayland a window already mapped is unmapped and mapped again first.
--- There present() can only raise a window with an activation token taken
--- from an input event on one of the client's own surfaces, and the daemon
--- reads the keyboard from evdev, so it has none: GNOME Shell only marked the
--- covered page as demanding attention, and the toggle's next press found it
--- still covered (tests/hardware/desktop/run_window_toggle.sh). A window mapped anew
--- is focused as any new window is; GTK keeps its WebKit view, its page and
--- its size, so the page is raised, not reopened.
--- @param window userdata The Gtk.Window.
--- @param take_focus boolean False for a window that must not take the keyboard.
function M._present_gtk_window(window, take_focus)
	if window.visible and take_focus and DisplayServer.is_wayland() then window:hide() end
	if not window.visible then window:show_all() end
	if take_focus then window:present() end
end

--- Focuses a GTK window, bringing it to the front (Linux only).
--- @param app_name string The app name.
--- @return boolean presented Native presentation retained the exact window.
function M._focus_gtk_window(app_name)
	if not _gtk_available or not _lgi then return false end
	local wref = _gtk_windows[app_name]
	if not wref or not wref.window then
		Logger.debug(LOG, "GTK window '%s' not found — cannot focus.", app_name)
		return false
	end
	local ok, err = pcall(M._present_gtk_window, wref.window, true)
	if not ok then
		Logger.error(LOG, "GTK window '%s' could not be presented: %s.", app_name, tostring(err))
		return false
	end
	if _gtk_windows[app_name] ~= wref then return false end
	Logger.debug(LOG, "GTK window '%s' focused.", app_name)
	return true
end


-- =========================================
-- =========================================
-- ======= 8/ Initialisation ===============
-- =========================================
-- =========================================

--- Returns only the acknowledged native window readiness cached by initialization.
--- Physical key capture is a separate capability and is never inferred here.
--- @return boolean available
function M.native_available() return _native_ready and _gtk_available == true end

--- Initialises the webview manager. Probes for GTK availability.
function M.init()
	_native_query_generation = _native_query_generation + 1
	local query_generation = _native_query_generation
	_native_ready = false
	local native_probe_ready
	_gtk_available, native_probe_ready = _probe_gtk()
	Logger.info(LOG, "WebView manager initialised (GTK available: %s).", tostring(_gtk_available))
	if _gtk_available then
		SystemAppearance.ensure_started(_lgi, require("core.events.loop"), require("core.timing.engine.timings"))
	end
	if _native_query_generation == query_generation then _native_ready = _gtk_available == true and native_probe_ready == true end
end

--- Retires owned pages without discarding a refused exact native cleanup.
--- @return boolean retired All owned page and native capabilities acknowledged release.
function M.shutdown()
	if _shutting_down then return false end
	_shutting_down = true
	if not _shutdown_gate_owner then
		local gate = _daemon_state.input_capture_gate
		_shutdown_gate_owner = { gate = gate, release = type(gate) == "table" and gate.release_all or nil }
	end
	local gate_owner = _shutdown_gate_owner
	_native_query_generation = _native_query_generation + 1
	_native_ready = false
	local retired = true
	local app_names = {}
	for app_name in pairs(_windows) do app_names[#app_names + 1] = app_name end
	for _, app_name in ipairs(app_names) do
		if M.hide(app_name) ~= true then retired = false end
	end
	-- Direct native harness callers can own a window without a logical page.
	local native_names = {}
	for app_name in pairs(_gtk_windows) do
		if _windows[app_name] == nil then native_names[#native_names + 1] = app_name end
	end
	for _, app_name in ipairs(native_names) do
		local native = _gtk_windows[app_name]
		if native then
			local called, accepted = pcall(M._destroy_gtk_window, app_name, native.epoch)
			if not called or accepted ~= true then retired = false end
		end
	end
	-- Retry only captured document owners whose native/input retirement was admitted.
	local documents = {}
	for entry in pairs(_document_debts) do documents[#documents + 1] = entry end
	for _, entry in ipairs(documents) do
		if entry.close_allowed and retire_document_entry(entry) ~= true then retired = false end
	end
	if next(_windows) ~= nil or next(_gtk_windows) ~= nil
		or next(_document_windows) ~= nil or next(_document_debts) ~= nil then retired = false end
	if retired then
		local gate = _daemon_state.input_capture_gate
		if gate ~= gate_owner.gate or (type(gate) == "table" and gate.release_all ~= gate_owner.release) then
			retired = false
		elseif type(gate_owner.release) == "function" then
			local called, accepted = pcall(gate_owner.release)
			if not called or accepted == false or _daemon_state.input_capture_gate ~= gate_owner.gate
				or gate.release_all ~= gate_owner.release then retired = false end
		end
		if not retired then Logger.error(LOG, "Input ownership shutdown refused.") end
	end
	if retired then _shutdown_gate_owner = nil end
	_shutting_down = false
	if retired then Logger.info(LOG, "WebView manager shut down.") end
	return retired
end

ContextPrepareApi = M.prepare_app_contextual_title
ContextFieldsApi = M.contextual_title_fields
ContextCurrentApi = M.contextual_title_current
ContextShowOwner = M.show
ContextCreateOwner = M._create_gtk_window
ContextWindowTitleOwner = M.window_title

-- Auto-init on module load so the GTK probe runs once.
M.init()


--- Exposes the page-message decoder and the reply encoder to tests.
M._js_value_to_lua_for_test = _js_value_to_lua
M._send_response_to_js_for_test = _send_response_to_js

return M
