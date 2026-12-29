--- shortcuts/ui/action_picker/init.lua

--- ==============================================================================
--- MODULE: Action Picker UI
--- DESCRIPTION:
--- Webview-based, searchable, categorised action chooser. Replaces the native
--- hs.chooser used to assign an action to a gesture / shortcut slot, rendering
--- the shared frontend at _shared/ui/action_picker/ so the AHK and Hammerspoon
--- drivers show an identical picker.
---
--- FEATURES & RATIONALE:
--- 1. Singleton replacement — a second target supersedes the prior window and
---    bridge, so a queued message can never confirm against the prior callback.
--- 2. Caller-agnostic — M.open(opts, on_confirm) takes a pre-built, categorised
---    action list ({id,label,category}); the catalogue is assembled by the caller
---    (it already knows the ordered names + labels), so this module is reusable by
---    any slot type.
--- 3. The page reports the chosen id back through the action_picker_bridge
---    usercontent channel; the host invokes on_confirm(id) and closes.
--- ==============================================================================

local M = {}

local hs         = hs
local ui_builder = require("core.ui.ui.builder")
local Logger     = require("core.logger.engine.logger")
local i18n       = require("core.i18n.engine.i18n")
local Paths      = require("core.fs.engine.paths")
local Json       = require("core.text.engine.json")
local WebviewResult = require("core.ui.adapters.webview_result")
local ControllerPool = require("core.ui.ui.webview_controller_pool").new(function(name)
	return hs.webview.usercontent.new(name)
end, Logger)
local ProgramProviderPicker = require("apps.engine.program_provider_picker")
local PresentationPrepareOwner = rawget(ui_builder, "prepare_app_presentation")
local PresentationContextPrepareOwner = rawget(ui_builder, "prepare_app_contextual_title")
local PresentationFieldsOwner = rawget(ui_builder, "presentation_fields")
local PresentationCurrentOwner = rawget(ui_builder, "presentation_current")
local PresentationShowOwner = rawget(ui_builder, "show_webview")
local PresentationGeometryOwner = rawget(ui_builder, "get_app_geometry")
local PresentationFrameOwner = rawget(ui_builder, "get_centered_frame")

local LOG = "action_picker"





-- ====================================
-- ====================================
-- ======= 1/ Constants & State =======
-- ====================================
-- ====================================

local _webview     = nil
local _usercontent = nil
local _session_serial = 0
local _active_session = nil

-- Window geometry is resolved at open time from the shared manifest
-- (ui_builder.get_app_geometry → _shared/ui/apps.manifest.json, SSoT). No local
-- width/height constant: hardcoding here is what caused the cross-driver drift.

-- The frontend lives in the cross-driver _shared/ui/ tree (shared with the
-- Windows WebView2 host); both drivers resolve it through Paths.shared.
local ASSETS_DIR = (Paths.shared("ui/action_picker") or "") .. "/"





-- =============================
-- =============================
-- ======= 2/ Public API =======
-- =============================
-- =============================

--- Closes one exact picker session without letting a stale close affect its successor.
--- @param session table Session identity.
--- @return boolean closed Whether this session still owned the window.
local function close_session(session)
	if _active_session ~= session or session.closing then return false end
	session.closing = true
	local webview = session.webview
	if webview then
		local ok, result = pcall(function() return webview:delete() end)
		if not ok or result == false then
			pcall(Logger.error, LOG, "Action picker close did not commit; exact WebView retained: %s.", tostring(result))
			session.closing = false
			return false
		end
		session.webview = nil
		if _webview == webview then _webview = nil end
	end
	session.retired = true
	local bridge = session.usercontent
	if bridge then
		local released, result = ControllerPool.release(session.controller_lease)
		if not released then
			pcall(Logger.error, LOG, "Action picker callback cleanup remains pending: %s.", tostring(result))
			session.closing = false
			return false
		end
		session.usercontent = nil
		if _usercontent == bridge then _usercontent = nil end
	end
	ProgramProviderPicker.close(session.providers)
	if _active_session == session then _active_session = nil end
	session.closing = false
	return true
end

--- Open the action picker for a new target, replacing any prior target.
--- @param opts table { title, label, current, items, allow_native (bool),
---   native_label, send_vocabulary, parameter_strings, prompt_choices,
---   default_count, vision_choices, language_choices, edit_current_label }; the
---   last seven come from
---   ShortcutUtils.picker_parameter_fields and turn the page's editor on.
--- @param on_confirm function Invoked with the chosen action id, and the value the
---   page's editor collected for it, if any, on a pick. An explicit false return
---   refuses settlement and keeps the picker retryable.
--- @return boolean opened
function M.open(opts, on_confirm)
	opts = type(opts) == "table" and opts or {}
	local presentation_id = rawget(opts, "presentation_id")
	local presentation_suffix = rawget(opts, "presentation_suffix")
	if presentation_suffix ~= nil and presentation_id == nil then return false end
	local presentation_receipt, presentation_title, presentation_label, presentation_live
	local replacement_serial
	if presentation_id ~= nil then
		if getmetatable(opts) ~= nil or type(presentation_id) ~= "string"
			or not presentation_id:match("^[a-z][a-z0-9_]*$")
			or rawget(opts, "title") ~= nil or rawget(opts, "label") ~= nil then return false end
		local function owners_live()
			return getmetatable(opts) == nil and rawget(opts, "presentation_id") == presentation_id
				and rawget(opts, "title") == nil and rawget(opts, "label") == nil
				and rawget(opts, "presentation_suffix") == presentation_suffix
				and getmetatable(ui_builder) == nil and rawget(package.loaded, "core.ui.ui.builder") == ui_builder
				and rawget(ui_builder, "prepare_app_presentation") == PresentationPrepareOwner
				and (presentation_suffix == nil or (type(PresentationContextPrepareOwner) == "function"
					and rawget(ui_builder, "prepare_app_contextual_title") == PresentationContextPrepareOwner))
				and rawget(ui_builder, "presentation_fields") == PresentationFieldsOwner
				and rawget(ui_builder, "presentation_current") == PresentationCurrentOwner
				and rawget(ui_builder, "show_webview") == PresentationShowOwner
				and rawget(ui_builder, "get_app_geometry") == PresentationGeometryOwner
				and rawget(ui_builder, "get_centered_frame") == PresentationFrameOwner
				and type(PresentationPrepareOwner) == "function" and type(PresentationFieldsOwner) == "function"
				and type(PresentationCurrentOwner) == "function" and type(PresentationShowOwner) == "function"
				and type(PresentationGeometryOwner) == "function" and type(PresentationFrameOwner) == "function"
		end
		if not owners_live() then return false end
		local previous, serial = _active_session, _session_serial
		if presentation_suffix ~= nil then
			presentation_receipt = PresentationContextPrepareOwner("action_picker", presentation_id, presentation_suffix)
		else
			presentation_receipt = PresentationPrepareOwner("action_picker", presentation_id)
		end
		if presentation_receipt == nil or not owners_live() or _active_session ~= previous
			or _session_serial ~= serial then return false end
		presentation_live = function()
			return owners_live() and PresentationCurrentOwner(presentation_receipt) == true
		end
		if not presentation_live() then return false end
		presentation_title, presentation_label = PresentationFieldsOwner(presentation_receipt)
		if type(presentation_title) ~= "string"
			or (presentation_suffix == nil and type(presentation_label) ~= "string")
			or (presentation_suffix ~= nil and presentation_label ~= nil)
			or not presentation_live() or _active_session ~= previous or _session_serial ~= serial then return false end
		replacement_serial = serial
	end

	if _active_session then
		Logger.debug(LOG, "Replacing the open action picker with the new target…")
		if close_session(_active_session) ~= true then
			Logger.warn(LOG, "Action picker replacement refused; prior native owner retained.")
			return false
		end
	end

	if presentation_live and (not presentation_live() or _active_session ~= nil
		or _session_serial ~= replacement_serial) then return false end
	local controller_lease, uc = ControllerPool.reserve("action_picker")
	if not controller_lease then
		Logger.error(LOG, "Error creating usercontent bridge: %s.", tostring(uc))
		return false
	end
	if presentation_live and (not presentation_live() or _active_session ~= nil
		or _session_serial ~= replacement_serial) then
		local released, detail = ControllerPool.release(controller_lease)
		if not released then Logger.error(LOG, "Action picker unpublished bridge cleanup remains pending: %s.", tostring(detail)) end
		return false
	end
	_session_serial = _session_serial + 1
	local session = {
		epoch = _session_serial,
		on_confirm = on_confirm,
		settled = false,
		settling = false,
		usercontent = uc,
		controller_lease = controller_lease,
		webview = nil,
		providers = { packet = { unavailable = true } },
	}
	_active_session = session
	_usercontent = uc
	local adapter_ok, adapter = pcall(require, "core.process.adapters.program_providers")
	session.providers = ProgramProviderPicker.capture(adapter_ok and adapter or nil)
	if _active_session ~= session then
		ProgramProviderPicker.close(session.providers)
		return false
	end

	if presentation_live and not presentation_live() then
		close_session(session)
		return false
	end
	local payload = {
		title             = presentation_title or opts.title or "",
		label             = presentation_label or opts.label or i18n.get("dialog.action_picker.label"),
		current           = opts.current or "none",
		allowNative       = opts.allow_native == true,
		nativeLabel       = opts.native_label or "",
		noneLabel         = i18n.get("dialog.action_picker.disabled"),
		searchPlaceholder = i18n.get("dialog.action_picker.search"),
		noResults         = i18n.get("dialog.action_picker.no_results"),
		cancelLabel       = i18n.get("button.cancel"),
		-- The catalogue, then the user's workflows and the tray's rows as presets.
		items             = require("shortcuts.engine.actions.picker_sections").append(opts.items or {}, {
			translate = i18n.get,
			workflows = function() return require("shortcuts.engine.workflows").choices() end,
			menu_nodes = function()
				local ManifestMenu = require("menu.engine.manifest_menu")
				local Menu = require("menu.ui.init")
				local tree = type(Menu.published_tree) == "function" and Menu.published_tree() or nil
				return require("menu.engine.item_ref").picker_tree(tree, ManifestMenu.row_ref,
					ManifestMenu.resolve_menu_ref)
			end,
		}),
		-- The page's own editor for send_text / send_key / send_shortcut: Command
		-- is the portable "primary" modifier of a captured shortcut, and a
		-- program parameter names a POSIX executable.
		executableSyntax  = "posix",
		commandIsPrimary  = true,
		sendVocabulary    = opts.send_vocabulary,
		parameterStrings  = opts.parameter_strings,
		-- The llm_prompt editor's choices and the count a binding without its own uses
		promptChoices     = opts.prompt_choices,
		defaultCount      = opts.default_count,
		-- The llm_vision editor's backends, each with its default vision model
		visionChoices     = opts.vision_choices,
		-- The llm_language editor's target languages, the interface language first
		languageChoices   = opts.language_choices,
		editCurrentLabel  = opts.edit_current_label,
		programProviders = session.providers.packet,
		programProviderStrings = ProgramProviderPicker.strings(i18n.get),
	}

	local function push_init()
		if _active_session ~= session or session.retired or session.closing or not session.webview then return end
		if presentation_live and not presentation_live() then
			close_session(session)
			return
		end
		local target = session.webview
		local ok_enc, js = pcall(hs.json.encode, payload)
		if presentation_live and (not presentation_live() or _active_session ~= session
			or session.webview ~= target) then
			if _active_session == session then close_session(session) end
			return
		end
		-- Fixed metadata only: the catalogue and native errors can echo user data.
		-- One report per failure kind and page, like the editor siblings.
		local function report(kind)
			if session.retired or session.webview ~= target then return end
			session.init_failures = session.init_failures or {}
			if session.init_failures[kind] then return end
			session.init_failures[kind] = true
			Logger.error(LOG, "Action picker initialization %s; the page stays without its catalogue.", kind)
		end
		if not ok_enc or type(js) ~= "string" then return report("could not be encoded") end
		local submitted, result = pcall(function()
			return target:evaluateJavaScript("init(" .. js .. ")", function(_, script_error)
				if WebviewResult.is_error(script_error) then report("failed in the page") end
			end)
		end)
		if not submitted then return report("submission raised") end
		if result ~= target then report("submission was refused") end
	end

	local bound, bind_error = ControllerPool.bind(controller_lease, function(msg)
		if _active_session ~= session or session.retired or session.closing then return end
		if type(msg) ~= "table" then return end
		local body = msg.body
		if type(body) ~= "table" then return end
		if body.action == "ready" then
			push_init()
		elseif body.action == "cancel" then
			close_session(session)
		elseif body.action == "new_workflow" then
			-- The workflow editor opens; the workflow saved there is bound here.
			local callback = session.on_confirm
			close_session(session)
			require("shortcuts.ui.menu.user_workflows").open({ on_created = function(id)
				Logger.callback(LOG, "New workflow binding", callback, "run_workflow", id)
			end })
		elseif body.action == "confirm" then
			if session.settled then
				close_session(session)
				return
			end
			if session.settling then return end
			-- A confirmation that names no action is a page defect, refused on the
			-- three drivers with the picker left open: it never means "none"
			if type(body.id) ~= "string" or body.id == "" then
				Logger.warn(LOG, "Refused a confirmation that names no action; the picker stays open.")
				return
			end
			session.settling = true
			local id = body.id
			-- A value the page's editor collected travels with the pick.
			local admitted, parameter = ProgramProviderPicker.confirm(session.providers, id, body)
			if _active_session ~= session then
				session.settling = false
				return
			end
			if not admitted then
				session.settling = false
				if _active_session == session and session.webview then
					pcall(function() session.webview:evaluateJavaScript("programProviderRefused()") end)
				end
				return
			end
			local reason_ok, reason = pcall(function()
				return id == "run_program" and type(parameter) == "string"
					and require("shortcuts.ui.menu.utils").program_assignment_reason(parameter) or nil
			end)
			if _active_session ~= session then
				session.settling = false
				return
			end
			if not reason_ok then
				session.settling = false
				Logger.error(LOG, "Program availability observation failed; keeping the picker open.")
				return
			end
			if reason then
				session.settling = false
				-- Refusal reasons are strings; native hs.json.encode accepts tables only.
				local encoded, argument = pcall(function()
					if type(reason) ~= "string" or not utf8.len(reason) then return nil end
					return Json.quote(reason)
				end)
				if _active_session ~= session or session.retired or session.closing or not session.webview then return end
				if not encoded or type(argument) ~= "string" or argument == "" then
					Logger.error(LOG, "Action picker refusal could not be encoded (content withheld).")
					return
				end
				pcall(function() session.webview:evaluateJavaScript("programProviderRefused(" .. argument .. ")") end)
				return
			end
			local callback = session.on_confirm
			local callback_ok, callback_result = Logger.callback(
				LOG, "Action picker confirmation", callback, id, parameter)
			session.settling = false
			if not callback_ok then return end
			if callback_result == false then
				Logger.warn(LOG, "Action picker confirmation was refused; keeping the picker open.")
				return
			end
			session.settled = true
			close_session(session)
		end
	end)
	if not bound then
		Logger.error(LOG, "Action picker callback binding did not commit: %s.", tostring(bind_error))
		close_session(session)
		return false
	end

	local geo = ui_builder.get_app_geometry("action_picker")
	if not geo then
		close_session(session)
		return false
	end
	local native_options = {
		delete_on_close = true,
		frame         = ui_builder.get_centered_frame(geo.width, geo.height),
		style_masks   = { "titled", "closable", "resizable", "utility" },
		usercontent   = uc,
		assets_dir    = ASSETS_DIR,
		on_navigation = function(action)
			if action == "didFinishNavigation" then
				push_init()
			end
			return true
		end,
		on_close      = function()
			-- Native deletion can report on_close synchronously and then throw.
			-- Only the acknowledged caller may retire choices in that interval.
			if session.closing then return end
			if _active_session == session then
				session.webview = nil
				_webview = nil
				close_session(session)
			end
		end,
	}
	if presentation_live then
		if not presentation_live() or _active_session ~= session then
			if _active_session == session then close_session(session) end
			return false
		end
		native_options.app_id = "action_picker"
		native_options.presentation_id = presentation_id
		native_options.presentation_receipt = presentation_receipt
		native_options.is_current = function()
			return _active_session == session and not session.closing and presentation_live()
		end
	else
		native_options.title = opts.title or i18n.get("dialog.action_picker.label")
	end
	local webview
	if presentation_live then
		webview = PresentationShowOwner(native_options)
	else
		webview = ui_builder.show_webview(native_options)
	end
	if _active_session ~= session then
		if webview and type(webview.delete) == "function" then
			if _active_session ~= nil then
				-- A successor was admitted while the factory returned: it keeps the
				-- picker, and the abandoned candidate is only deleted.
				local deleted, outcome = pcall(function() return webview:delete() end)
				if not deleted or outcome == false then
					Logger.error(LOG, "Action picker superseded window was not deleted.")
				end
			else
				-- on_close may run synchronously while the factory is still returning.
				-- Re-publish the exact candidate so a refused rollback remains retryable
				-- and blocks any successor picker.
				session.webview = webview
				_active_session = session
				_webview = webview
				_usercontent = session.usercontent
				if close_session(session) ~= true then
					Logger.error(LOG, "Action picker reentrant candidate cleanup remains pending.")
				end
			end
		end
		return false
	end
	if not webview then
		close_session(session)
		return false
	end
	session.webview = webview
	_webview = webview
	if not ControllerPool.attach(controller_lease, webview) or not ControllerPool.commit(controller_lease) then
		close_session(session)
		return false
	end
	local automation_ok, automation = pcall(require, "shortcuts.adapters.apple_shortcuts_native")
	ProgramProviderPicker.capture_automation(session.providers, automation_ok and automation or nil, function(packet)
		if _active_session ~= session or session.closing or not session.webview then return end
		payload.automationProviders = packet
		local encoded, data = pcall(hs.json.encode, packet)
		if encoded and type(data) == "string" then
			pcall(function() session.webview:evaluateJavaScript("updateAutomationProviders(" .. data .. ")") end)
		end
	end)
	Logger.info(LOG, "Action picker opened (%d item(s)).", #payload.items)
	return true
end

--- Close and destroy the picker window.
--- @return boolean committed
function M.close()
	if not _active_session then return true end
	return close_session(_active_session)
end

return M
