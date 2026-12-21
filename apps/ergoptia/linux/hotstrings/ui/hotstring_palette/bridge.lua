--- hotstrings/ui/hotstring_palette/bridge.lua

--- ==============================================================================
--- BRIDGE HANDLER: Hotstring Palette
--- DESCRIPTION:
--- The quick search over the user's hotstrings on Linux: binds the shared
--- palette session (_shared/hotstrings/engine/catalogue/palette_session.lua) to the
--- WebKit manager's exact page epoch. The page lists the live hotstrings; a
--- chosen one is typed into the window the user came from, once the palette
--- closed and gave the focus back. New and Edit open the personal editor on
--- the hotstring; « pause 15 » pauses the daemon for that long.
--- Bridge name: "hotstring_palette_bridge"
--- ==============================================================================

local Session = require("hotstrings.engine.catalogue.palette_session")
local Catalogue = require("hotstrings.engine.catalogue.palette_catalogue")
local Logger = require("core.logger.engine.shim")
local Json = require("core.text.engine.json")

local M = { bridge_name = Session.BRIDGE_NAME }
local APP = Session.APP_ID
local LOG = Session.APP_ID
-- The keys the page binds to 1 to 9: Ctrl on Linux, as in every GTK app.
local KEYS = { modifier = "ctrl", modifier_label = "Ctrl+" }
-- The searches the up arrow recalls, for the daemon's life: the palette
-- reopens on the same list.
local _history = {}
local active

--- Revokes one session without touching a replacement page.
--- @param owner table Session owner.
local function retire(owner)
	if active ~= owner then return end
	active = nil
	owner.session:close()
end

--- The display name of a category, in the user's language.
--- @param id string
--- @return string
local function category_label(id)
	local I18n = require("core.i18n.engine.i18n")
	local translated = I18n.get("category." .. id)
	if translated ~= "category." .. id then return translated end
	local category = require("hotstrings.engine.catalogue.config").get_category(id)
	local description = type(category) == "table" and category.description or nil
	if type(description) == "table" then
		local text = description[I18n.get_locale()] or description.en
		if type(text) == "string" and text ~= "" then return text end
	elseif type(description) == "string" and description ~= "" then
		return description
	end
	return id
end

--- Types one hotstring's text at the destination retained when the palette opened.
--- @param owner table
--- @param record table The mapping the chosen row lists.
--- @return boolean scheduled
local function insert_later(owner, record)
	local Manager = require("shortcuts.engine.manager")
	local publication = owner.publication
	if not publication then
		Logger.warn(LOG, "Insertion refused: no text destination was retained when the palette opened.")
		return false
	end
	local delay = require("core.timing.engine.timings").ms("ui", "hotstring_palette_insert_delay_ms") / 1000
	require("core.events.timer_scheduler").after(delay, function()
		Logger.start(LOG, "Typing the hotstring chosen in the palette…")
		local typed
		if record.kind == "keys" then
			local tokens = require("hotstrings.engine.output_tokens").parse(record.output).tokens
			local result = require("hotstrings.engine.injector").inject_tokens(0, tokens, record.is_private == true,
				nil, publication)
			typed = type(result) == "table" and result.ok == true
		else
			typed = Manager.insert_text(record.output, publication)
		end
		if typed then Logger.success(LOG, "Hotstring typed.")
		else Logger.warn(LOG, "The hotstring could not be typed in the window the palette was opened from.") end
	end)
	return true
end

--- Opens the personal editor with the palette's request.
--- @param intent table { kind, trigger, output? }
--- @return boolean opened
local function open_editor(intent)
	local manager = require("core.ui.ui.webview_manager")
	-- An open editor keeps its document; the request opens its form there.
	if manager.current_epoch("hotstring_editor") ~= nil then
		local encoded = Json.encode(intent)
		if type(encoded) ~= "string" then error("the palette's editor request could not be encoded") end
		manager.eval_js("hotstring_editor", "if(window.openIntent)window.openIntent(" .. encoded .. ")")
		return manager.show("hotstring_editor") == true
	end
	require("hotstrings.ui.hotstring_editor.bridge").set_pending_intent(intent)
	return manager.show("hotstring_editor") == true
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
			local entries, records = Catalogue.build(require("hotstrings.engine.catalogue.config").palette_mappings(),
				category_label)
			owner.records = records
			owner.entries = entries
			return entries
		end,
		categories = function() return Catalogue.categories(owner.entries or {}) end,
		keys = function() return KEYS end,
		clipboard = function() return Clipboard.read_for_preview() end,
		history = function() return _history end,
		remember = function(history) _history = history end,
		insert = function(entry) return insert_later(owner, owner.records[entry.id]) end,
		copy = function(entry) return Clipboard.write(owner.records[entry.id].output) == true end,
		share = function(line) return Clipboard.write(line) == true end,
		edit = function(entry)
			return open_editor({ kind = "edit", trigger = owner.records[entry.id].trigger })
		end,
		create = function(trigger, output)
			return open_editor({ kind = "create", trigger = trigger, output = output })
		end,
		pause = function(minutes) return require("shortcuts.engine.timed_pause_owner").start(minutes) end,
		cancel = function() end,
	}
end

--- Opens the palette, or brings forward the one already open.
--- @param options table|nil { query? } The opening filter (« #category »).
--- @return boolean opened
function M.open(options)
	options = options or {}
	local manager = require("core.ui.ui.webview_manager")
	if active and active.opening then return false end
	if active and manager.current_epoch(APP) == active.epoch then return manager.show(APP) == true end
	if active then retire(active) end
	-- The window the user typed in, retained before the palette takes the focus.
	local owner = { opening = true, publication = require("shortcuts.engine.manager").capture_text_destination() }
	owner.session = Session.new(ports(owner, options))
	active = owner
	Logger.start(LOG, "Opening the hotstring palette…")
	local ok, opened = pcall(manager.show, APP)
	if not ok or opened ~= true then
		retire(owner)
		Logger.error(LOG, "The hotstring palette window could not open: %s.", tostring(opened))
		return false
	end
	if active ~= owner then return false end
	owner.opening = false
	owner.epoch = owner.epoch or manager.current_epoch(APP)
	if owner.epoch == nil then
		retire(owner)
		Logger.error(LOG, "The hotstring palette has no native page ownership.")
		return false
	end
	Logger.success(LOG, "Hotstring palette window opened.")
	return true
end

--- Handles only messages from the currently owned native page.
--- @param payload any Page message; ids come from the offered catalogue.
--- @param _state table|nil Unused daemon state.
--- @param context table Native manager context with epoch and close capability.
--- @return nil Responses use the page's receiveHotstringPalette callback.
function M.on_message(payload, _state, context)
	local owner = active
	local manager = require("core.ui.ui.webview_manager")
	local epoch = type(context) == "table" and context.epoch or nil
	if not owner or epoch == nil or manager.current_epoch(APP) ~= epoch then return nil end
	-- WebKit can deliver ready while show() is still creating the native view.
	if owner.epoch == nil then owner.epoch = epoch end
	if owner.epoch ~= epoch then return nil end
	local reply, close = owner.session:handle(payload)
	if active ~= owner or manager.current_epoch(APP) ~= epoch then return nil end
	if close then
		if type(context.close_owned_window) == "function" and context.close_owned_window() == true then
			retire(owner)
			Logger.info(LOG, "Hotstring palette window closed.")
		else
			Logger.warn(LOG, "The hotstring palette close was refused; its session is retained.")
		end
		return nil
	end
	if type(reply) == "table" then
		local encoded = Json.encode(reply)
		if type(encoded) ~= "string" then error("the hotstring palette state could not be encoded") end
		manager.eval_js(APP, "if(window.receiveHotstringPalette)window.receiveHotstringPalette(" .. encoded .. ")")
	end
	return nil
end

--- Retires only the session belonging to the closed page.
--- @param epoch number Closed native page epoch.
function M.on_window_closed(epoch)
	if active and active.epoch == epoch then retire(active) end
end

--- Test seam: forgets the session and the history.
function M._reset()
	active = nil
	_history = {}
end

return M
