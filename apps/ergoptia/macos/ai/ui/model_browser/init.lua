--- ai/ui/model_browser/init.lua

--- ==============================================================================
--- MODULE: Model Browser Window
--- DESCRIPTION:
--- Floating webview that renders the curated LLM model catalogue as a sortable,
--- filterable table and lets the user pick a model. Replaces the old hs.chooser
--- list with the _shared/ui/model_browser/ HTML/CSS/JS frontend, so the macOS
--- (Hammerspoon) and Windows (AHK + WebView2) drivers share one model browser
--- instead of each maintaining its own (hs.chooser vs AHK ListView).
---
--- FEATURES & RATIONALE:
--- 1. Native data proxy: the Lua backend builds the normalised model list from the
---    shared catalogue + the per-backend install scan and injects it via
---    evaluateJavaScript("injectModels(…)"), so the page never reads files itself.
--- 2. Singleton window: a second M.open() while visible brings the window to front
---    and refreshes the catalogue instead of stacking duplicates.
--- 3. Thin bridge: "select_model" and "open_url" keep their historic callers; the
---    selector page owner (ai/ui/menu/models/selector_page.lua) also answers
---    download, delete, custom-model and disable actions through on_action, and
---    each one runs the tray's own code path.
--- ==============================================================================

local M = {}
local WebviewResult = require("core.ui.adapters.webview_result")

local Logger     = require("core.logger.engine.logger")
local DeferredWork = require("core.timing.engine.deferred_work")
local Paths      = require("core.fs.engine.paths")
local ui_builder = require("core.ui.ui.builder")
local i18n       = require("core.i18n.engine.i18n")
local ModelCatalogue = require("ai.engine.local_servers.model_catalogue")

local LOG = "model_browser"

-- Window geometry is resolved at open time from the shared manifest
-- (ui_builder.get_app_geometry → _shared/ui/apps.manifest.json, SSoT). No local
-- width/height constant: hardcoding here is what caused the cross-driver drift.

local _wv        = nil
local _wv_committed = false
local _focus_owner = nil
local _ucc       = nil
local _releasing_controller = false
local _ready     = false
local _queued    = {}
local _on_select = nil   -- callback(name) invoked when the user picks a model
local _ctx       = nil   -- last-opened context, kept for catalogue refresh
local _selection_owner = nil
local _javascript_failures = {}
local _session = 0
local _rejected_session_logged = false

--- Releases a callback only after the native controller acknowledges its unref.
--- @param controller userdata|table|nil Exact controller to release.
--- @return boolean released Refusals retain cleanup-only ownership.
local function release_controller(controller)
	if _releasing_controller then return false end
	if controller == nil or _ucc ~= controller then return true end
	_releasing_controller = true
	local ok, result = pcall(controller.setCallback, controller, nil)
	local released = ok and result == controller
	if released then
		if _ucc == controller then _ucc = nil end
	else
		Logger.error(LOG, "Model browser callback release did not commit; exact controller retained: %s.", tostring(result))
	end
	_releasing_controller = false
	return released
end

-- The shared UI assets live in the app folder's _shared/ui/model_browser/. Resolved
-- through the single shared-tree resolver (Paths.shared); the trailing slash is
-- preserved because ui_builder concatenates asset filenames directly onto this
-- directory.
local ASSETS_DIR = (Paths.shared("ui/model_browser") or "") .. "/"

-- Actions the selector page owner answers through its on_action callback.
local PAGE_ACTIONS = {
	select_model = true, download_model = true, delete_model = true, remove_custom_model = true,
	disable_model = true, add_model = true, add_provider = true, group_action = true, row_action = true,
}





-- ====================================
-- ====================================
-- ======= 1/ Javascript Bridge =======
-- ====================================
-- ====================================

--- Reports native submission and asynchronous execution failures without payloads.
--- @param view userdata|table The exact native recipient.
--- @param code string Raw JavaScript to evaluate.
--- @return boolean submitted Whether the native view accepted the script.
local function submit_javascript(view, code)
	local failures = _javascript_failures
	local session, controller, focus_owner = _session, _ucc, _focus_owner
	local function current()
		return focus_owner ~= nil and _focus_owner == focus_owner and _wv == view
			and _ucc == controller and _session == session and _wv_committed == true
	end
	local function report(category)
		if not current() then return end
		if failures[category] then return end
		failures[category] = true
		-- Native errors can echo the catalogue payload; report only fixed metadata
		Logger.error(LOG, "Model browser JavaScript %s; repeats suppressed for this window.", category)
	end
	local ok, result = pcall(function()
		return view:evaluateJavaScript(code, function(_, script_error)
			if WebviewResult.is_error(script_error) then report("execution failed") end
		end)
	end)
	if not ok then report("submission raised"); return false end
	if result ~= view then report("submission refused"); return false end
	return current()
end

--- Queues catalogue scripts until the native page reports readiness.
--- @param code string Raw JavaScript to evaluate.
local function eval(code)
	if not _wv then return false end
	if _ready then
		return submit_javascript(_wv, code)
	else
		table.insert(_queued, { code = code, session = _session })
		if #_queued > 50 then table.remove(_queued, 1) end
		return true
	end
end




-- =========================================
--- ==========================================
-- ======= 2/ Catalogue Construction =========
--- ==========================================
-- =========================================

--- Builds the normalised catalogue payload the page expects.
--- @param ctx table { presets, active_backend, active_model, models_mgr }.
--- @return table { backend, active, models = { … } }.
local function build_catalogue(ctx)
	-- The selector page owner builds the whole multi-backend payload itself.
	if type(ctx.build_payload) == "function" then return ctx.build_payload() end
	local backend = ctx.active_backend or "mlx"
	return ModelCatalogue.build(ctx.presets, backend, ctx.active_model,
		function(display_name)
			if not ctx.models_mgr or type(ctx.models_mgr.is_model_installed) ~= "function" then
				return false
			end
			local ok, installed = pcall(ctx.models_mgr.is_model_installed, display_name)
			return ok and installed == true
		end)
end

--- Encodes and injects the catalogue into the page.
--- @param ctx table The open context.
local function inject_catalogue(ctx)
	local session, view, controller = _session, _wv, _ucc
	if _ctx ~= ctx or _wv_committed ~= true then return end
	local built, payload = pcall(build_catalogue, ctx)
	if not built or type(payload) ~= "table" or type(payload.models) ~= "table" then
		Logger.error(LOG, "Model catalogue could not be built; the browser was not updated.")
		return false
	end
	if _ctx ~= ctx or _session ~= session or _wv ~= view or _ucc ~= controller or _wv_committed ~= true then return false end
	payload.session = session
	local ok, json    = pcall(hs.json.encode, payload)
	if not ok or not json then
		Logger.warn(LOG, "Failed to encode the model catalogue as JSON.")
		return
	end
	Logger.done(LOG, "Injecting %d model(s) (backend=%s).", #payload.models, tostring(payload.backend))
	if _session ~= session or _wv ~= view or _ucc ~= controller or _wv_committed ~= true then return end
	return eval("injectModels(" .. json .. ")")
end





-- ===========================================
-- ===========================================
-- ======= 3/ Window Lifecycle Helpers =======
-- ===========================================
-- ===========================================

--- Flushes the queued JS calls now that the page is ready.
local function flush_queue()
	local view, controller, session = _wv, _ucc, _session
	_ready = true
	local q = _queued
	_queued = {}
	for _, entry in ipairs(q) do
		if _wv ~= view or _ucc ~= controller or _session ~= session or _wv_committed ~= true then return end
		if entry.session == session then submit_javascript(view, entry.code) end
	end
end

--- Creates one usercontent controller scoped to one browser window session.
--- @return userdata|table|nil controller
local function create_ucc()
	local created, controller_or_err = xpcall(function()
		return hs.webview.usercontent.new("model_browser_bridge")
	end, debug.traceback)
	if not created or controller_or_err == nil then
		Logger.error(LOG, "Failed to create the model browser bridge: %s.",
			tostring(controller_or_err))
		return nil
	end
	local controller = controller_or_err
	_ucc = controller
	local callback_set, callback_err = xpcall(function()
		return controller:setCallback(function(msg)
			if _ucc ~= controller then return end
			if type(msg) ~= "table" then return end
			local body = msg.body
			if type(body) == "string" and body == "ready" then
				if _wv_committed ~= true then return end
				local session = _session
				flush_queue()
				if _ucc == controller and _session == session and _wv_committed == true and _ctx then inject_catalogue(_ctx) end
				return
			end

			-- host_bridge.js's makeHostBridge() posts non-string payloads RAW (no
			-- JSON.stringify) on WKWebView — WebKit itself converts the JS object into
			-- a native Lua table, so `body` already IS that table here. Passing it
			-- through hs.json.decode (which expects a JSON *string*) always threw,
			-- and the bare pcall around it swallowed the error with zero logging —
			-- matching the convention already used by action_picker / hotstring_editor
			-- / hotstrings_config_window / metrics_apps, read the table directly.
			if type(body) ~= "table" then return end
			if _wv_committed ~= true then return end
			if body.session ~= _session then
				if not _rejected_session_logged then
					_rejected_session_logged = true
					local received = type(body.session) == "number" and body.session or type(body.session)
					Logger.debug(LOG, "Rejected model browser action (received_session=%s, current_session=%d); repeats suppressed for this operation.",
						tostring(received), _session)
				end
				return
			end

			if PAGE_ACTIONS[body.action] and type(_ctx.on_action) == "function" then
				local context, session = _ctx, _session
				Logger.info(LOG, "Model selector action: %s.", body.action)
				local ok, accepted = Logger.callback(LOG, "Model selector action", context.on_action, body)
				if _ctx ~= context or _session ~= session or _wv_committed ~= true then return end
				if ok and accepted == true and (body.action == "select_model" or body.action == "disable_model") then
					M.close()
				elseif (ok and accepted == true) or body.action == "group_action" then
					-- A refused tool too: the page already drew its click as running,
					-- and only a new payload brings the outcome and its reason back.
					inject_catalogue(context)
				end
				return
			end
			if body.action == "select_model" and type(body.name) == "string" and body.name ~= "" then
				if _selection_owner ~= nil then return end
				local selection = { context = _ctx, callback = _on_select, session = _session }
				_selection_owner = selection
				Logger.info(LOG, "Model selected via browser: %s.", body.name)
				if _selection_owner ~= selection or _session ~= selection.session or _wv_committed ~= true then
					if _selection_owner == selection then _selection_owner = nil end
					return
				end
				local callback_ok, callback_result = Logger.callback(
					LOG, "Model browser selection", selection.callback, body.name)
				if _selection_owner ~= selection then return end
				_selection_owner = nil
				if not callback_ok then return end
				if callback_result == false then
					Logger.warn(LOG, "Model browser selection was refused; keeping the browser open.")
					return
				end
				if _session == selection.session and _ctx == selection.context and _on_select == selection.callback then M.close() end
			elseif body.action == "open_url" and type(body.url) == "string" then
				if ui_builder.open_http_url(body.url) then
					Logger.info(LOG, "Opened model source URL.")
				end
			elseif body.action == "close" then
				-- The page's Escape (PCK-19): the web view holds the keyboard.
				M.close()
			end
		end)
	end, debug.traceback)
	if not callback_set or callback_err ~= controller then
		release_controller(controller)
		Logger.error(LOG, "Failed to bind the model browser bridge: %s.",
			tostring(callback_err))
		return nil
	end
	return controller
end





-- =============================
-- =============================
-- ======= 4/ Public API =======
-- =============================
-- =============================

--- Opens (or brings to front) the model browser window.
--- @param ctx table { presets, active_backend, active_model, models_mgr, on_select }.
---   An explicit false from on_select refuses settlement and keeps the browser open.
--- @return boolean opened True only when a browser window is available.
function M.open(ctx)
	if type(ctx) ~= "table" then
		Logger.error(LOG, "M.open() requires a context table.")
		return false
	end
	if _releasing_controller then return false end
	if not _wv and not release_controller(_ucc) then return false end
	_session = _session + 1
	_rejected_session_logged = false
	local session = _session
	_ctx       = ctx
	_on_select = type(ctx.on_select) == "function" and ctx.on_select or nil

	-- Singleton: reuse the existing window and just refresh the catalogue.
	if _wv then
		if _wv_committed ~= true then
			if M.close() ~= true then return false end
		else
			Logger.info(LOG, "Model browser already open — bringing to front and refreshing.")
			local view, controller, focus_owner = _wv, _ucc, _focus_owner
			ui_builder.force_focus(view, false, { is_current = function()
				return focus_owner ~= nil and _focus_owner == focus_owner
					and _wv == view and _ucc == controller and _session == session and _wv_committed == true
			end })
			if _session ~= session or _wv_committed ~= true then return false end
			return inject_catalogue(ctx) == true
		end
	end

	Logger.start(LOG, "Opening model browser (backend=%s)…", tostring(ctx.active_backend))

	local usercontent = create_ucc()
	if usercontent == nil then return false end
	_ucc = usercontent
	_javascript_failures = {}
	_ready  = false
	_queued = {}

	local final_html = ui_builder.build_injected_html(ASSETS_DIR)

	local geo = ui_builder.get_app_geometry("model_browser")
	if not geo then
		release_controller(usercontent)
		return false
	end
	local candidate = nil
	local closed = false
	local focus_owner = {}
	_focus_owner = focus_owner
	local function candidate_is_owned()
		return closed ~= true and candidate ~= nil and _wv == candidate
			and _ucc == usercontent and _focus_owner == focus_owner
	end
	local function candidate_is_active()
		return candidate_is_owned() and _wv_committed == true
	end
	local show_ok, webview_or_err = xpcall(function()
		return ui_builder.show_webview({
			delete_on_close = true,
			frame             = ui_builder.get_centered_frame(geo.width, geo.height),
			title             = i18n.get("model_browser.window_title"),
			style_masks       = { "titled", "closable", "miniaturizable", "resizable" },
			allow_new_windows = false,
			usercontent       = usercontent,
			html_string       = final_html,
			on_navigation     = function(action)
				if action == "didFinishNavigation" then
					DeferredWork.after(require("core.timing.engine.timings").sec("ui", "webview_navigation_flush_delay_ms"), function()
						if not candidate_is_active() then return end
						local navigation_session = _session
						if not _ready then flush_queue() end
						if not candidate_is_active() or _session ~= navigation_session then return end
						if _ctx then inject_catalogue(_ctx) end
					end, "model_browser.navigation")
				end
				return true
			end,
			on_close          = function()
				closed = true
				if _wv ~= candidate then return end
				_wv = nil
				_wv_committed = false
				release_controller(usercontent)
				_ready = false
				_queued = {}
				_selection_owner = nil
			end,
			on_webview_created = function(owned)
				if _wv ~= nil or _ucc ~= usercontent then return false end
				candidate = owned
				_wv = owned
				_wv_committed = false
				return true
			end,
			is_current = function()
				return candidate_is_owned()
			end,
		})
	end, debug.traceback)
	local webview = show_ok and webview_or_err or nil
	if webview == nil or webview ~= candidate or closed then
		if candidate ~= nil and _wv == candidate and M.close() ~= true then
			Logger.error(LOG, "Model browser construction rollback remains pending.")
		end
		if candidate == nil or _wv ~= candidate then release_controller(usercontent) end
		Logger.error(LOG, "Model browser WebView creation failed.")
		return false
	end
	_wv_committed = true

	-- Safety: flush after 1.5 s if the ready handshake never arrives.
	DeferredWork.after(require("core.timing.engine.timings").sec("ui", "webview_ready_safety_flush_ms"), function()
		if not candidate_is_active() or _ready then return end
		local fallback_session = _session
		flush_queue()
		if candidate_is_active() and _session == fallback_session and _ctx then inject_catalogue(_ctx) end
	end, "model_browser.ready_fallback")

	Logger.success(LOG, "Model browser created.")
	return true
end

--- The open window, for ui/window_toggle (nil when closed).
--- @return userdata|nil view
function M.window() return _wv end

--- Closes the model browser window if open.
function M.close()
	if _releasing_controller then return false end
	if not _wv then return release_controller(_ucc) end
	_focus_owner = nil
	local owned = _wv
	local owned_ucc = _ucc
	-- Fence bridge work before crossing the native boundary. A thrown delete is
	-- ambiguous: the exact object remains cleanup-only until a retry settles it.
	_wv_committed = false
	local deleted, delete_err = xpcall(function() return owned:delete() end, debug.traceback)
	if not deleted then
		-- The native boundary is uncertain after a throw. Keep the exact object so
		-- a later close can retry instead of creating a second singleton window.
		if _wv == nil then
			_wv = owned
		end
		if _ucc == nil then _ucc = owned_ucc end
		Logger.error(LOG, "Model browser close did not commit; exact WebView retained: %s.",
			tostring(delete_err))
		return false
	end
	if _wv == owned then
		_wv = nil
		_wv_committed = false
		_ready = false
		_queued = {}
		_selection_owner = nil
	end
	local controller_settled = release_controller(owned_ucc)
	Logger.info(LOG, "Model browser closed.")
	return controller_settled
end

--- Re-sends the payload to the open page, after a runtime or model change.
--- @return boolean refreshed False when no page is open.
function M.refresh()
	if not _wv or _wv_committed ~= true or not _ctx then return false end
	return inject_catalogue(_ctx) == true
end

--- Shows one row's download percentage on the open page.
--- @param update table { backend, name, percent }.
--- @return boolean sent False when no page is open.
function M.inject_progress(update)
	if not _wv or _wv_committed ~= true or type(update) ~= "table" then return false end
	local ok, json = pcall(hs.json.encode, { backend = update.backend, name = update.name, percent = update.percent })
	if not ok or not json then
		Logger.warn(LOG, "Failed to encode a download percentage as JSON.")
		return false
	end
	return eval("injectProgress(" .. json .. ")")
end

--- Shows a local backend's runtime install percentage in its group header.
--- @param update table { backend, percent }.
--- @return boolean sent False when no page is open.
function M.inject_install_progress(update)
	if not _wv or _wv_committed ~= true or type(update) ~= "table" then return false end
	local ok, json = pcall(hs.json.encode, { backend = update.backend, percent = update.percent })
	if not ok or not json then
		Logger.warn(LOG, "Failed to encode a runtime install percentage as JSON.")
		return false
	end
	return eval("injectInstallProgress(" .. json .. ")")
end

--- Whether the page is open.
--- @return boolean
function M.is_open()
	return _wv ~= nil and _wv_committed == true
end

-- Exposed for unit tests only — pure catalogue-normalisation helpers with no
-- window/webview dependency, so the data shape the page consumes is locked down.
M._parse_billions  = ModelCatalogue.parse_billions
M._build_catalogue = build_catalogue

return M
