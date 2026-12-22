--- shortcuts/ui/sequences_editor.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Editor Window (macOS)
--- DESCRIPTION:
--- Presents the shared editor of the double taps and sequences
--- (_shared/ui/shortcut_sequences_editor) in an owned WebView and binds it to
--- the shared session (_shared/shortcuts/engine/sequences/editor.lua): this host
--- reads and writes config.toml through the preferences owner, opens the shared
--- action picker and has the running shortcuts read the file after each change.
---
--- FEATURES & RATIONALE:
--- 1. A write is conditional on the bytes it was computed from, so an edit made
---    elsewhere in between is never overwritten.
--- 2. An action that needs a value stays listed and greyed, with the reason:
---    this window has no place to ask for it.
--- 3. Works while paused, as every configuration window does (EDD-1).
--- ==============================================================================

local M = {}
local Logger = require("core.logger.engine.logger")
local ui_builder = require("core.ui.ui.builder")
local Editor = require("shortcuts.engine.sequences.editor")
local Sequences = require("shortcuts.engine.sequences")
local Driver = require("shortcuts.engine.sequences.driver")
local Display = require("shortcuts.engine.sequences.display")
local Manifest = require("menu.engine.manifest_reader")
local I18n = require("core.i18n.engine.i18n")
local WebviewResult = require("core.ui.adapters.webview_result")
local WebviewChannel = require("core.ui.adapters.webview_channel")
local Json = require("core.text.engine.json")
local LOG = Editor.APP_ID
local BRIDGE = Editor.BRIDGE_NAME
local DRIVER = "macos"
local active, retiring

--- Settles exact native handles without reviving their page authority.
--- @param owner table Retired window owner.
--- @return boolean released
local function release(owner)
	if owner.controller then
		local ok, result = pcall(owner.controller.setCallback, owner.controller, nil)
		if not ok or result == false then return false end
		owner.controller = nil
	end
	if owner.view then
		local ok, result = pcall(owner.view.delete, owner.view)
		if not ok or result == false then return false end
		owner.view = nil
	end
	return true
end

--- Revokes callbacks before any native close operation can reenter the host.
--- @param owner table Current window owner.
--- @param native_closed boolean|nil Whether the native close already happened.
--- @return boolean closed
local function close(owner, native_closed)
	if active ~= owner then return false end
	active = nil
	owner.session:close()
	if native_closed then owner.view = nil end
	retiring = owner
	if not release(owner) then
		Logger.error(LOG, "The shortcut sequence editor retained native close ownership.")
		return false
	end
	retiring = nil
	Logger.info(LOG, "Shortcut sequence editor closed.")
	return true
end

--- Delivers the session state only to its current native page.
--- @param owner table Window owner.
--- @param state table The session's page state.
--- @return boolean submitted
local function send(owner, state)
	if active ~= owner or not owner.view then return false end
	local view = owner.view
	local encoded_ok, encoded = pcall(Json.encode, state)
	if not encoded_ok or type(encoded) ~= "string" then
		Logger.error(LOG, "The shortcut sequence editor state could not be encoded.")
		return false
	end
	local accepted, receipt = pcall(function()
		return view:evaluateJavaScript(
			"if(window.receiveShortcutSequences)window.receiveShortcutSequences(" .. encoded .. ")",
			function(_, script_error)
				if WebviewResult.is_error(script_error) then
					Logger.error(LOG, "The shortcut sequence editor page refused its state.")
				end
			end)
	end)
	if not accepted or receipt ~= view then
		Logger.error(LOG, "The shortcut sequence editor state could not reach its page.")
		return false
	end
	return active == owner and owner.view == view
end

--- Writes rows to config.toml, then has the running shortcuts read them.
--- @param updates table
--- @return boolean committed
local function write(updates)
	local Preferences = require("settings.engine.preferences.preferences")
	local called, committed = pcall(function()
		local _, source = Sequences.read_config()
		return Preferences.publish_owned(require("settings.engine.paths").get("ConfigTomlPath"),
			Preferences.prepare_shortcut_updates(source, updates), source)
	end)
	if not called or committed ~= true then
		Logger.error(LOG, "The shortcut sequences could not be saved: %s.", tostring(committed))
		return false
	end
	Sequences.reload()
	return true
end

--- Opens the shared action picker for a trigger.
local function pick(trigger, current, on_picked)
	local gestures = require("gestures.engine")
	local items = require("layouts.ui.menu.keyboard_slots").build_action_items(gestures)
	-- Greys the actions whose requirement is absent (the AI switched off).
	require("shortcuts.ui.menu.utils").picker_parameter_fields(gestures, items)
	for _, item in ipairs(items) do
		if item.type == "action" and gestures.get_action_parameter_spec(item.id) then
			item.parameter, item.parameterValue = nil, nil
			item.disabled, item.hint = true, I18n.get("shortcut_sequences.editor.needs_value")
		end
	end
	return require("shortcuts.ui.action_picker").open({
		title = Display.trigger(DRIVER, trigger, I18n.get), current = current, items = items,
	}, function(action)
		if type(action) ~= "string" or gestures.get_action_parameter_spec(action) then return false end
		return on_picked(action)
	end) == true
end

--- The ports of one editor session.
local function ports(owner)
	return {
		driver = DRIVER,
		read = function() return (Sequences.read_config()) end,
		write = write,
		pick = pick,
		label = function(action) return require("gestures.engine").get_action_label(action) end,
		slots = Driver.assigned_slots,
		claimed = function()
			local Keyboard = require("keyboard.engine")
			return Driver.claimed_modifiers(Sequences.modifiers(), Keyboard.claims_tap, function(key)
				local tap = Keyboard.get_tap_action(key)
				if tap == "none" then return nil end
				return require("tap_hold.ui.menu_tap_holds").action_label(Keyboard, tap)
			end)
		end,
		manifest_default = Manifest.default_for,
		manifest_rows = Manifest.declared_section_entries,
		presets = function(key) return Manifest.find_declared_entry_by_path(key).preset_values end,
		suspend = Sequences.suspend,
		push = function(state) send(owner, state) end,
	}
end

--- Opens or focuses the editor window.
--- @return boolean opened
function M.open()
	if retiring then
		if not release(retiring) then return false end
		retiring = nil
	end
	if active then
		local owner = active
		if not owner.view then return false end
		return ui_builder.force_focus(owner.view, false, { is_current = function() return active == owner end }) == true
	end
	Logger.start(LOG, "Opening the shortcut sequence editor…")
	local owner = {}
	owner.session = Editor.new(ports(owner))
	active = owner
	local ok, result = xpcall(function()
		local geometry = assert(ui_builder.get_app_geometry("shortcut_sequences_editor"), "shortcut sequence editor geometry is missing")
		local frame = ui_builder.get_centered_frame(geometry.width, geometry.height)
		local channel, refusal = WebviewChannel.new(BRIDGE)
		owner.controller = assert(channel, "shortcut sequence editor bridge creation failed: " .. tostring(refusal))
		local callback_result = owner.controller:setCallback(function(message)
			if active ~= owner then return end
			local payload = type(message) == "table" and message.body or nil
			local handled, reply, close_window = xpcall(function() return owner.session:handle(payload) end,
				debug.traceback)
			if not handled then
				Logger.error(LOG, "A shortcut sequence editor request failed: %s.", tostring(reply))
				return
			end
			if close_window then close(owner); return end
			if type(reply) == "table" then send(owner, reply) end
		end)
		if callback_result == false then error("shortcut sequence editor bridge callback was refused") end
		return ui_builder.show_webview({
			delete_on_close = true,
			frame = frame, app_id = Editor.APP_ID,
			style_masks = WebviewChannel.resizable_style(),
			assets_dir = require("core.fs.engine.paths").shared("ui/" .. Editor.APP_ID) .. "/",
			usercontent = owner.controller, allow_new_windows = false,
			is_current = function() return active == owner end,
			on_webview_created = function(view)
				owner.view = view
				return active == owner
			end,
			on_close = function() if active == owner then close(owner, true) end end,
		})
	end, debug.traceback)
	if not ok or not result or active ~= owner then
		if active == owner then close(owner) end
		Logger.error(LOG, "The shortcut sequence editor could not open: %s.", tostring(result))
		return false
	end
	Logger.success(LOG, "Shortcut sequence editor opened.")
	return true
end

return M
