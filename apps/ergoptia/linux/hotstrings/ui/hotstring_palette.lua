--- hotstrings/ui/hotstring_palette.lua

--- ==============================================================================
--- BRIDGE HANDLER: Hotstring Palette
--- DESCRIPTION:
--- The quick search over the user's hotstrings on Linux: binds the shared
--- palette session (_shared/hotstrings/engine/catalogue/palette_session.lua) to the
--- WebKit manager's exact page epoch (core/ui/ui/session_window.lua). The page lists the live hotstrings; a
--- chosen one is typed into the window the user came from, once the palette
--- closed and gave the focus back. New and Edit open the personal editor on
--- the hotstring; « pause 15 » pauses the daemon for that long. The same window is
--- the list at the caret of a trigger with several results (`M.choose`), and the
--- palette of a « {palette:#category} » hotstring, which types the choice itself.
--- Bridge name: "hotstring_palette_bridge"
--- ==============================================================================

local Session = require("hotstrings.engine.catalogue.palette_session")
local Ports = require("hotstrings.engine.catalogue.palette_ports")
local Catalogue = require("hotstrings.engine.catalogue.palette_catalogue")
local ChoiceSession = require("hotstrings.engine.catalogue.choice_session")
local Logger = require("core.logger.engine.shim")
local Json = require("core.text.engine.json")
local SessionWindow = require("core.ui.ui.session_window")

local M = { bridge_name = Session.BRIDGE_NAME }
local LOG = Session.APP_ID
-- The keys the page binds to 1 to 9: Ctrl on Linux, as in every GTK app.
local KEYS = { modifier = "ctrl", modifier_label = "Ctrl+" }
-- The searches the up arrow recalls, for the daemon's life: the palette
-- reopens on the same list.
local _recall = { history = {} }
local window = SessionWindow.new({ app_id = Session.APP_ID, name = "hotstring palette", receive = "receiveHotstringPalette" })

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

--- Runs `fn` once the palette closed and the focus went back.
--- @param fn function
local function after_close(fn)
	local delay = require("core.timing.engine.timings").ms("ui", "hotstring_palette_insert_delay_ms") / 1000
	require("core.events.timer_scheduler").after(delay, fn)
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
	after_close(function()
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
--- @param options table See `M.open`.
--- @return table ports
local function ports(owner, options)
	return Ports.new({
		recall = _recall,
		clipboard = require("clipboard.adapters.clipboard"),
		mappings = require("hotstrings.engine.catalogue.config").palette_mappings,
		category_label = category_label,
		keys = function() return KEYS end,
		insert = function(record) return insert_later(owner, record) end,
		after_close = after_close,
		open_editor = open_editor,
		pause = require("shortcuts.engine.timed_pause_owner").start,
	}, options)
end

--- The hotstrings the palette lists now.
--- @return table entries
--- @return table records Map id -> the mapping it lists.
function M.catalogue()
	return Catalogue.build(require("hotstrings.engine.catalogue.config").palette_mappings(), category_label)
end

--- Opens the palette, or brings forward the one already open.
--- @param options table|nil { query?, catalogue?, chosen? }: the opening filter
---   (« #category »); the only rows to offer, as `M.catalogue` returns them; who types
---   the chosen record, instead of the palette.
--- @return boolean opened
function M.open(options)
	options = options or {}
	-- A window already open is not handed to a trigger that waits for its own.
	if options.chosen and window:is_open() then return false end
	return window:open(function()
		-- The window the user typed in, retained before the palette takes the focus.
		local owner = { publication = require("shortcuts.engine.manager").capture_text_destination() }
		owner.session = Session.new(ports(owner, options))
		return owner
	end)
end

--- Shows a short list at the caret and reports the line chosen once the window closed.
--- @param request table { lines = the texts to show, chosen = function(index),
---   place = function({ w, h }) -> { x, y }|nil, where a window of a size goes }
--- @return boolean opened
function M.choose(request)
	if window:is_open() then return false end
	local manager = require("core.ui.ui.webview_manager")
	manager.set_placement(Session.APP_ID, request.place)
	local opened = window:open(function()
		return { session = ChoiceSession.new({
			lines = request.lines,
			keys = function() return KEYS end,
			chosen = function(index) after_close(function() request.chosen(index) end) end,
			-- Nothing was erased: the trigger is on screen as it was typed.
			cancelled = function() Logger.debug(LOG, "The choice list closed without a choice.") end,
		}) }
	end)
	manager.set_placement(Session.APP_ID, nil)
	return opened
end

--- Handles only messages from the currently owned native page.
--- @param payload any Page message; ids come from the offered catalogue.
--- @param _state table|nil Unused daemon state.
--- @param context table Native manager context with epoch and close capability.
--- @return nil Responses use the page's receiveHotstringPalette callback.
function M.on_message(payload, _state, context)
	return window:on_message(payload, context)
end

--- Retires only the session belonging to the closed page.
--- @param epoch number Closed native page epoch.
function M.on_window_closed(epoch)
	window:on_window_closed(epoch)
end

--- Test seam: forgets the session and the history.
function M._reset()
	window:reset()
	_recall.history = {}
end

return M
