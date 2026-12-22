--- hotstrings/ui/hotstring_palette.lua

--- ==============================================================================
--- MODULE: Hotstring Palette Window
--- DESCRIPTION:
--- The quick search over the user's hotstrings on macOS: presents the shared
--- page (_shared/ui/hotstring_palette) in an owned WebView and binds it to the
--- shared session (_shared/hotstrings/engine/catalogue/palette_session.lua). A
--- chosen hotstring is typed into the application the user came from, once the
--- palette closed and that application is frontmost again. New and Edit open
--- the personal editor on the hotstring; « pause 15 » pauses for that long.
---
--- FEATURES & RATIONALE:
--- 1. The keycaps name the keys of the active input source: the digit row is
---    read through hs.keycodes.map, so an AZERTY Mac shows « ⌘& », the key the
---    user presses.
--- 2. Leaving the window closes it (the page's blur), as a palette does.
--- ==============================================================================

local M = {}
local Logger = require("core.logger.engine.logger")
local ui_builder = require("core.ui.ui.builder")
local Session = require("hotstrings.engine.catalogue.palette_session")
local Catalogue = require("hotstrings.engine.catalogue.palette_catalogue")
local WebviewResult = require("core.ui.adapters.webview_result")
local WebviewChannel = require("core.ui.adapters.webview_channel")
local Json = require("core.text.engine.json")
local LOG = Session.APP_ID
local BRIDGE = Session.BRIDGE_NAME
-- The ANSI key codes of the digit row 1 to 9, in that order (Events.h).
local DIGIT_KEY_CODES = { 18, 19, 20, 21, 23, 22, 26, 28, 25 }
-- The searches the up arrow recalls, for the session of Hammerspoon.
local _history = {}
local active, retiring

--- The labels of the digit row on the active input source.
--- @return table|nil Nine labels, nil when a key has no character.
local function digit_labels()
	local labels = {}
	for index, code in ipairs(DIGIT_KEY_CODES) do
		local char = hs.keycodes.map[code]
		if type(char) ~= "string" or char == "" then return nil end
		labels[index] = char:upper()
	end
	return labels
end

--- The display name of a category, in the user's language.
--- @param id string
--- @return string
local function category_label(id)
	local translated = require("core.i18n.engine.i18n").get("category." .. id)
	if translated ~= "category." .. id then return translated end
	local described = require("hotstrings.engine.expander").get_meta_description(id)
	if type(described) == "string" and described ~= "" then return described end
	return id
end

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
		Logger.error(LOG, "The hotstring palette retained native close ownership.")
		return false
	end
	retiring = nil
	Logger.info(LOG, "Hotstring palette window closed.")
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
		Logger.error(LOG, "The hotstring palette state could not be encoded.")
		return false
	end
	local accepted, receipt = pcall(function()
		return view:evaluateJavaScript(
			"if(window.receiveHotstringPalette)window.receiveHotstringPalette(" .. encoded .. ")",
			function(_, script_error)
				if WebviewResult.is_error(script_error) then
					Logger.error(LOG, "The hotstring palette page refused its state.")
				end
			end)
	end)
	if not accepted or receipt ~= view then
		Logger.error(LOG, "The hotstring palette state could not reach its page.")
		return false
	end
	return active == owner and owner.view == view
end

--- Types one hotstring into the application the palette was opened from.
--- @param owner table
--- @param record table The mapping the chosen row lists.
--- @return boolean scheduled
local function insert_later(owner, record)
	local app = owner.frontmost
	if app == nil then
		Logger.warn(LOG, "Insertion refused: no application was frontmost when the palette opened.")
		return false
	end
	local delay = require("core.timing.engine.timings").ms("ui", "hotstring_palette_insert_delay_ms") / 1000
	pcall(app.activate, app)
	require("core.events.timer_scheduler").after(delay, function()
		Logger.start(LOG, "Typing the hotstring chosen in the palette…")
		local Utils = require("hotstrings.engine.expander.utils")
		local ok, typed
		if record.kind == "keys" then ok, typed = pcall(Utils.emit_tokens, Utils.tokens_from_repl(record.repl))
		else ok, typed = pcall(Utils.emit_text, record.output) end
		if ok and typed ~= false then Logger.success(LOG, "Hotstring typed.")
		else Logger.warn(LOG, "The hotstring could not be typed: %s.", tostring(typed)) end
	end)
	return true
end

--- Opens the personal editor with the palette's request.
--- @param intent table { kind, trigger, output? }
--- @return boolean opened
local function open_editor(intent)
	return require("hotstrings.ui.hotstring_editor").open_with_intent(intent) ~= false
end

--- The ports of one palette session.
--- @param owner table
--- @param options table { query? }
--- @return table ports
local function ports(owner, options)
	local Clipboard = require("clipboard.adapters.clipboard")
	return {
		query = options.query,
		entries = function()
			local entries, records = Catalogue.build(require("hotstrings.engine.expander").palette_mappings(),
				category_label)
			owner.records, owner.entries = records, entries
			return entries
		end,
		categories = function() return Catalogue.categories(owner.entries or {}) end,
		keys = function() return { modifier = "meta", modifier_label = "⌘", digits = digit_labels() } end,
		clipboard = function() return Clipboard.read_for_preview() end,
		history = function() return _history end,
		remember = function(history) _history = history end,
		insert = function(entry) return insert_later(owner, owner.records[entry.id]) end,
		copy = function(entry) return Clipboard.write(owner.records[entry.id].output) == true end,
		share = function(line) return Clipboard.write(line) == true end,
		edit = function(entry) return open_editor({ kind = "edit", trigger = owner.records[entry.id].trigger }) end,
		create = function(trigger, output) return open_editor({ kind = "create", trigger = trigger, output = output }) end,
		pause = function(minutes) return require("shortcuts.engine.timed_pause_owner").start(minutes) end,
		cancel = function() end,
	}
end

--- Opens or focuses the palette window.
--- @param options table|nil { query? } The opening filter (« #category »).
--- @return boolean opened
function M.open(options)
	options = options or {}
	if retiring then
		if not release(retiring) then return false end
		retiring = nil
	end
	if active then
		local owner = active
		if not owner.view then return false end
		return ui_builder.force_focus(owner.view, false, { is_current = function() return active == owner end }) == true
	end
	Logger.start(LOG, "Opening the hotstring palette…")
	local owner = { frontmost = hs.application.frontmostApplication() }
	owner.session = Session.new(ports(owner, options))
	active = owner
	local ok, result = xpcall(function()
		local geometry = assert(ui_builder.get_app_geometry("hotstring_palette"), "hotstring palette geometry is missing")
		local frame = ui_builder.get_centered_frame(geometry.width, geometry.height)
		local channel, refusal = WebviewChannel.new(BRIDGE)
		owner.controller = assert(channel, "hotstring palette bridge creation failed: " .. tostring(refusal))
		local callback_result = owner.controller:setCallback(function(message)
			if active ~= owner then return end
			local payload = type(message) == "table" and message.body or nil
			local handled, reply, close_window = xpcall(function() return owner.session:handle(payload) end,
				debug.traceback)
			if not handled then
				Logger.error(LOG, "A hotstring palette request failed: %s.", tostring(reply))
				return
			end
			if close_window then close(owner); return end
			if type(reply) == "table" then send(owner, reply) end
		end)
		if callback_result == false then error("hotstring palette bridge callback was refused") end
		return ui_builder.show_webview({
			delete_on_close = true,
			frame = frame, app_id = Session.APP_ID,
			style_masks = WebviewChannel.resizable_style(),
			assets_dir = require("core.fs.engine.paths").shared("ui/" .. Session.APP_ID) .. "/",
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
		Logger.error(LOG, "The hotstring palette window could not open: %s.", tostring(result))
		return false
	end
	Logger.success(LOG, "Hotstring palette window opened.")
	return true
end

return M
