--- shortcuts/ui/action_picker/bridge.lua

--- ==============================================================================
--- BRIDGE HANDLER: Action Picker
--- Handles JS→Lua messages from _shared/ui/action_picker/.
--- Bridge name: "action_picker_bridge"
---
--- THE PROTOCOL THIS SPEAKS IS THE PAGE'S, NOT AN INVENTED ONE.
--- This handler used to answer "execute" and "search" and return three
--- hardcoded French labels. The page posts neither: it sends
--- {action="confirm", id=…} on a pick, {action="cancel"} on dismiss, and
--- "ready" once. Nothing on either side matched, so the picker did nothing on
--- Linux — and it also never received init(…), so it rendered empty. A bridge
--- answering messages that are never sent looks implemented from both ends.
---
--- THE HOST→PAGE PUSH. init(data) must be evaluated IN the webview after the
--- page reports "ready", and a bridge handler is given only (payload, state) —
--- no webview reference. The channel is webview_manager.eval_js(app, js), which
--- addresses the window by app name rather than handing the handler a webview it
--- could then keep past the window's life.
---
--- The require is deliberately lazy: this module is loaded BY the manager, so a
--- top-level require would be a cycle. Resolving it at push time also means a
--- handler exercised from a test without a GTK stack degrades to "no live
--- webview" instead of failing to load at all.
--- ==============================================================================

local M = {}
local ProgramProviderPicker = require("apps.engine.program_provider_picker")
M.bridge_name = "action_picker_bridge"

local Logger = require("core.logger.engine.shim")
local LOG = "bridge.action_picker"

local _session_serial = 0
local _active_session = nil

-- Forward declarations (defined before on_message for scoping).
local _handle_json, _handle_table

--- Handles a JSON string payload (shared — no duplicated JSON parsing).
function _handle_json(payload_str, state, context)
	local ok, data = pcall(function()
		local json_mod = require("core.text.engine.json")
		return json_mod.decode(payload_str)
	end)
	if not ok or type(data) ~= "table" then
		Logger.warn(LOG, "The picker page sent a text that is not a JSON message.")
		return nil
	end
	return _handle_table(data, state, context)
end

--- Builds the payload the page's init(data) expects.
---
--- The shape is the page's contract, not this driver's: title/label/
--- searchPlaceholder/cancelLabel/noneLabel strings, `current` (the id already
--- bound), `allowNative`, and an ordered `items` list of
--- {type="heading",level,text} / {type="action",id,label,disabled?,hint?}.
--- Every string comes from i18n — the three hardcoded French labels this
--- handler used to return were not translations of anything, they were invented
--- here.
---
--- The items are the gestures manager's picker items, built from the generated
--- catalogue: the same order and headings the other two drivers show. They used
--- to be a flat, alphabetical list of a hard-coded 42-id table, with no heading
--- at all and 38 of the actions this driver runs missing.
--- @param opts table|nil { title, label, current, allow_native, native_label,
---   items, send_vocabulary, parameter_strings, prompt_choices, vision_choices,
---   language_choices, default_count, edit_current_label }, every field optional.
--- @return table Payload for init(data).
function M.build_init_payload(opts)
	local o = type(opts) == "table" and opts or {}
	local i18n = require("core.i18n.engine.i18n")

	local items = type(o.items) == "table" and o.items or nil
	if not items then
		items = {}
		local ok_actions, Actions = pcall(require, "gestures.engine.manager")
		if not ok_actions or type(Actions.get_picker_items) ~= "function" then
			Logger.error(LOG, "Cannot build the action catalogue: the gestures action registry is unavailable.")
		else
			items = Actions.get_picker_items()
		end
	end

	-- The catalogue, then the user's workflows and the tray's rows as presets.
	items = require("shortcuts.engine.actions.picker_sections").append(items, {
		translate = i18n.get,
		workflows = function() return require("shortcuts.engine.workflows").choices() end,
		menu_nodes = function()
			local ManifestMenu = require("menu.engine.manifest_menu")
			return require("menu.engine.item_ref").picker_tree(require("menu.ui.command").tree(),
				ManifestMenu.row_ref, ManifestMenu.resolve_menu_ref)
		end,
	})

	-- The same keys macOS uses (macos/shortcuts/ui/action_picker/init.lua), so the two
	-- hosts show the same words rather than two translations of one idea.
	return {
		title             = o.title or "",
		label             = o.label or i18n.get("dialog.action_picker.label"),
		current           = o.current or "none",
		allowNative       = o.allow_native == true,
		nativeLabel       = o.native_label or "",
		noneLabel         = i18n.get("dialog.action_picker.disabled"),
		searchPlaceholder = i18n.get("dialog.action_picker.search"),
		noResults         = i18n.get("dialog.action_picker.no_results"),
		cancelLabel       = i18n.get("button.cancel"),
		items             = items,
		-- The page's own editor for send_text / send_key / send_shortcut, from
		-- the gestures manager's get_picker_parameter_fields; without them every
		-- action confirms at once and the native prompt asks. Ctrl is the
		-- primary modifier and a program parameter names a POSIX executable.
		executableSyntax  = "posix",
		commandIsPrimary  = false,
		sendVocabulary    = o.send_vocabulary,
		parameterStrings  = o.parameter_strings,
		-- The llm_prompt editor's choices and the "edit the current action"
		-- button, from the same get_picker_parameter_fields.
		promptChoices     = o.prompt_choices,
		-- The llm_vision editor's backends: { value, label, defaultModel }.
		visionChoices     = o.vision_choices,
		-- The llm_language editor's target languages: { value, label }, "ui" first.
		languageChoices   = o.language_choices,
		defaultCount      = o.default_count,
		editCurrentLabel  = o.edit_current_label,
		programProviders = _active_session and _active_session.providers.packet or nil,
		programProviderStrings = ProgramProviderPicker.strings(i18n.get),
	}
end

--- Options for the next init(…) push, set by whoever opens the picker.
--- Same shape as build_init_payload's argument; nil means "every default".
--- Module state rather than a parameter because the opener and the "ready"
--- message are two separate trips through the bridge, and only the second one
--- knows the page exists.
M.pending_opts = nil

--- Clears one exact picker session only after its owned page closes.
--- @param session table Session identity.
--- @param context table|nil Routed page context with an epoch-bound close method.
--- @return boolean closed
local function close_session(session, context)
	if _active_session ~= session then return false end
	local closed = false
	-- The close notice this hide may raise belongs to this call, not to a title-bar close
	session.closing = true
	if type(context) == "table" and type(context.close_owned_window) == "function" then
		closed = context.close_owned_window() == true
	else
		local ok_manager, Manager = pcall(require, "core.ui.ui.webview_manager")
		closed = ok_manager and type(Manager.hide) == "function"
			and Manager.hide("action_picker") == true
	end
	session.closing = false
	if not closed then
		Logger.error(LOG, "Action picker close refused; exact session %s retained.",
			tostring(session.epoch))
		return false
	end
	ProgramProviderPicker.close(session.providers)
	-- Window/provider retirement can synchronously open a different binding.
	if _active_session == session then
		_active_session = nil
		M.pending_opts = nil
	end
	return true
end

--- Opens a picker session for one binding target.
--- @param opts table Picker payload options.
--- @param on_confirm function Called with the selected action id, the daemon state
---   and the value the page's editor collected for it, if any.
--- @param on_cancel function|nil Called after a cancellation request.
--- @return boolean opened
function M.open(opts, on_confirm, on_cancel)
	if type(on_confirm) ~= "function" then
		Logger.error(LOG, "Action picker requires a confirmation callback.")
		return false
	end
	local ok_manager, Manager = pcall(require, "core.ui.ui.webview_manager")
	if not ok_manager or type(Manager.show) ~= "function"
		or type(Manager.hide) ~= "function" then
		Logger.error(LOG, "Action picker cannot open: webview manager is unavailable.")
		return false
	end

	local source_opts = type(opts) == "table" and opts or {}
	local presentation_id, suffix = rawget(source_opts, "presentation_id"), rawget(source_opts, "presentation_suffix")
	local contextual_receipt, presentation_live, pending_opts, presentation_title
	local previous, serial = _active_session, _session_serial
	if presentation_id ~= nil or suffix ~= nil then
		if getmetatable(source_opts) ~= nil or presentation_id == nil or suffix == nil
			or rawget(source_opts, "title") ~= nil or rawget(source_opts, "label") ~= nil then return false end
		local prepare, fields, current = rawget(Manager, "prepare_app_contextual_title"),
			rawget(Manager, "contextual_title_fields"), rawget(Manager, "contextual_title_current")
		local show, eval_js = rawget(Manager, "show"), rawget(Manager, "eval_js")
		local function owners_live()
			return getmetatable(source_opts) == nil and getmetatable(Manager) == nil
				and rawget(package.loaded, "core.ui.ui.webview_manager") == Manager
				and rawget(source_opts, "presentation_id") == presentation_id
				and rawget(source_opts, "presentation_suffix") == suffix
				and rawget(source_opts, "title") == nil and rawget(source_opts, "label") == nil
				and type(prepare) == "function" and rawget(Manager, "prepare_app_contextual_title") == prepare
				and type(fields) == "function" and rawget(Manager, "contextual_title_fields") == fields
				and type(current) == "function" and rawget(Manager, "contextual_title_current") == current
				and rawget(Manager, "show") == show and type(eval_js) == "function"
				and rawget(Manager, "eval_js") == eval_js
		end
		if not owners_live() then return false end
		contextual_receipt = prepare(presentation_id, suffix, source_opts)
		if contextual_receipt == nil or not owners_live() or _active_session ~= previous
			or _session_serial ~= serial then return false end
		presentation_live = function() return owners_live() and current(contextual_receipt) == true end
		if not presentation_live() then return false end
		local title = fields(contextual_receipt)
		if type(title) ~= "string" or not presentation_live() or _active_session ~= previous
			or _session_serial ~= serial then return false end
		pending_opts = {}
		for key, value in next, source_opts do pending_opts[key] = value end
		pending_opts.title = title
		presentation_title = title
	end

	if _active_session then
		local previous_session = _active_session
		local visible = type(Manager.is_visible) == "function"
			and Manager.is_visible("action_picker") == true
		if _active_session ~= previous_session then return false end
		-- Its close notice belongs to this replacement, not to a title-bar close
		previous_session.closing = true
		local hidden = not visible or Manager.hide("action_picker") == true
		previous_session.closing = false
		if not hidden then
			Logger.error(LOG, "Action picker replacement refused; prior session retained.")
			return false
		end
		if _active_session ~= previous_session then return false end
		ProgramProviderPicker.close(previous_session.providers)
		if _active_session ~= previous_session then return false end
		_active_session = nil
		M.pending_opts = nil
	end

	if presentation_live and (not presentation_live() or _active_session ~= nil
		or _session_serial ~= serial) then return false end

	_session_serial = _session_serial + 1
	local session = {
		epoch = _session_serial,
		on_confirm = on_confirm,
		on_cancel = on_cancel,
		settling = false,
		providers = { packet = { unavailable = true } },
		presentation_current = presentation_live and function()
			return presentation_live() and M.pending_opts == pending_opts
				and getmetatable(pending_opts) == nil and rawget(pending_opts, "title") == presentation_title
		end or nil,
	}
	_active_session = session
	local adapter_ok, adapter = pcall(require, "core.process.adapters.program_providers")
	session.providers = ProgramProviderPicker.capture(adapter_ok and adapter or nil)
	if _active_session ~= session then
		ProgramProviderPicker.close(session.providers)
		return false
	end
	M.pending_opts = pending_opts or (type(opts) == "table" and opts or {})
	local opened
	if presentation_live then
		opened = presentation_live() and Manager.show("action_picker", nil, contextual_receipt)
	else
		opened = Manager.show("action_picker")
	end
	if _active_session ~= session then
		ProgramProviderPicker.close(session.providers)
		return false
	end
	if opened ~= true then
		ProgramProviderPicker.close(session.providers)
		if _active_session == session then
			_active_session = nil
			M.pending_opts = nil
		end
		Logger.error(LOG, "Action picker native window could not be opened.")
		return false
	end
	if presentation_live and (not session.presentation_current() or _active_session ~= session) then
		if _active_session == session then close_session(session) end
		return false
	end
	-- The native page this session owns, so a title-bar close retires exactly it
	if type(Manager.current_epoch) == "function" then
		local epoch_ok, native_epoch = pcall(Manager.current_epoch, "action_picker")
		if epoch_ok and type(native_epoch) == "number" then session.native_epoch = native_epoch end
	end
	Logger.info(LOG, "Action picker session %d opened.", session.epoch)
	return true
end

--- Retires the session whose window the user closed from its title bar or
--- with the window manager's close key, as a cancel: the page sent nothing, so
--- without this the session, its pending options and its program discovery
--- outlived the window, as they do not on Windows (Close) or macOS (on_close).
--- @param epoch number Native page epoch the webview manager closed.
function M.on_window_closed(epoch)
	local session = _active_session
	if not session or session.closing or session.native_epoch == nil or session.native_epoch ~= epoch then return end
	session.cancelled = true
	if not session.confirmed and type(session.on_cancel) == "function" then
		local ok_cancel = pcall(session.on_cancel, nil)
		if not ok_cancel then Logger.error(LOG, "Action picker cancel callback failed; details withheld.") end
	end
	ProgramProviderPicker.close(session.providers)
	if _active_session == session then
		_active_session = nil
		M.pending_opts = nil
	end
	Logger.info(LOG, "Action picker session %d closed by its window.", session.epoch)
end

function M.is_open()
	return _active_session ~= nil
end

--- Pushes init(<payload>) into the live picker page.
---
--- Called on "ready" and only on "ready": evaluating init() before the page has
--- defined it is a silent no-op in the webview, which is exactly the failure this
--- whole handler was written to stop having.
--- @return boolean True when the push was handed to WebKit.
local function _push_init()
	-- The one START of the push: every return below closes it.
	Logger.start(LOG, "Action picker UI ready — pushing init()…")
	local session = _active_session
	local function title_current()
		return session == nil or session.presentation_current == nil
			or (session == _active_session and session.presentation_current() == true)
	end
	local function superseded()
		Logger.warn(LOG, "Action picker init() not pushed: its window was replaced or closed.")
		return false
	end
	if not title_current() then return superseded() end
	-- The same JSON module _handle_json decodes with. dkjson is the webview
	-- manager's optional dependency and is absent on a plain Lua host, so
	-- encoding through it made the push fail everywhere the decode half worked.
	local ok_json, json_mod = pcall(require, "core.text.engine.json")
	if not ok_json or type(json_mod.encode) ~= "function" then
		Logger.error(LOG, "Cannot push init(): the shared json module is unavailable — the page stays empty.")
		return false
	end
	local ok_payload, encoded = pcall(function()
		return json_mod.encode(M.build_init_payload(M.pending_opts))
	end)
	if not title_current() then return superseded() end
	if not ok_payload or type(encoded) ~= "string" then
		Logger.error(LOG, "Cannot push init(): payload encoding failed (%s).", tostring(encoded))
		return false
	end

	local ok_mgr, Manager = pcall(require, "core.ui.ui.webview_manager")
	if not ok_mgr or type(Manager.eval_js) ~= "function" then
		Logger.error(LOG, "Cannot push init(): webview_manager.eval_js is unavailable.")
		return false
	end

	if not title_current() then return superseded() end
	local pushed = Manager.eval_js("action_picker", "init(" .. encoded .. ")")
	if pushed then
		Logger.success(LOG, "Action picker initialized (%d byte(s) of payload).", #encoded)
	else
		-- The page said "ready", so a missing webview here means the window went
		-- away between the two trips. Warn rather than error: nothing is broken,
		-- but a START with no SUCCESS must not be left unexplained in the log.
		Logger.warn(LOG, "Action picker reported ready but its window is gone — init() not pushed.")
	end
	return pushed
end

--- Handles a structured table payload — the page's real protocol.
function _handle_table(data, state, context)
	local action = data.action

	if action == "confirm" then
		-- The id is what the user picked; "none" and "__native__" are the two
		-- specials the page prepends and are passed through unchanged so the
		-- caller decides what they mean.
		Logger.info(LOG, "Action picker confirmed: %s", tostring(data.id))
		local session = _active_session
		if session then
			if session.settling then return nil end
			if session.confirmed or session.cancelled then
				close_session(session, context)
				return nil
			end
			-- A confirmation that names no action is a page defect, refused on the
			-- three drivers with the picker left open: it never means "none"
			if type(data.id) ~= "string" or data.id == "" then
				Logger.warn(LOG, "Refused a confirmation that names no action; the picker stays open.")
				return nil
			end
			session.settling = true
			local id = data.id
			-- A value the page's editor collected travels with the pick.
			local admitted, parameter = ProgramProviderPicker.confirm(session.providers, id, data)
			if _active_session ~= session then
				session.settling = false
				return nil
			end
			if not admitted then
				session.settling = false
				local ok_manager, manager = pcall(require, "core.ui.ui.webview_manager")
				if ok_manager and type(manager.eval_js) == "function" and _active_session == session then
					manager.eval_js("action_picker", "programProviderRefused()")
				end
				return nil
			end
			local ok_callback, accepted = pcall(session.on_confirm, id, state, parameter)
			session.settling = false
			if not ok_callback then
				Logger.error(LOG, "Action picker confirmation callback failed; details withheld.")
				return nil
			end
			if accepted == false then
				Logger.warn(LOG, "Action picker confirmation was refused; keeping the session open.")
				return nil
			end
			if _active_session ~= session then return nil end
			session.confirmed = true
			close_session(session, context)
		elseif type(M.on_confirm) == "function" then
			pcall(M.on_confirm, data.id, state)
		end
		return nil
	end

	if action == "new_workflow" then
		-- The workflow editor opens; the workflow saved there is bound here.
		Logger.info(LOG, "Action picker asked for a new workflow.")
		local session = _active_session
		if not session or session.settling or session.confirmed or session.cancelled then return nil end
		local callback = session.on_confirm
		session.cancelled = true
		close_session(session, context)
		require("shortcuts.ui.user_workflows_bridge").open(state, { on_created = function(id)
			local ok_callback = pcall(callback, "run_workflow", state, id)
			if not ok_callback then Logger.error(LOG, "The new workflow could not be bound; details withheld.") end
		end })
		return nil
	end

	if action == "cancel" then
		Logger.info(LOG, "Action picker canceled.")
		local session = _active_session
		if session then
			if session.settling then return nil end
			if session.confirmed or session.cancelled then
				close_session(session, context)
				return nil
			end
			session.cancelled, session.settling = true, true
			if type(session.on_cancel) == "function" then
				pcall(session.on_cancel, state)
			end
			session.settling = false
			close_session(session, context)
		elseif type(M.on_cancel) == "function" then
			pcall(M.on_cancel, state)
		end
		return nil
	end

	if action == "ready" then
		_push_init()
		return nil
	end

	Logger.warn(LOG, "Unknown action from the picker page: %s", tostring(action))
	return nil
end

--- Handles an incoming JS message.
--- @param payload any  String or table from host_bridge.js.
--- @param state  table Daemon state { engine, keystats, config, llm, layout }.
--- @return any|nil  Response to send back to JS (if any).
function M.on_message(payload, state, context)
	if type(payload) == "string" then
		-- "ready" arrives as a bare string from the page's own post({action:…})
		-- only after JSON encoding, so the bare form is the host_bridge fallback.
		if payload == "ready" then
			_push_init()
			return nil
		end
		return _handle_json(payload, state, context)
	end

	if type(payload) == "table" then
		return _handle_table(payload, state, context)
	end

	Logger.warn(LOG, "Unknown payload type: %s", type(payload))
	return nil
end

return M
