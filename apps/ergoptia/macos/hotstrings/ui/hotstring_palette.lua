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
---    read through the key code adapter, so an AZERTY Mac shows « ⌘& », the key the
---    user presses.
--- 2. Leaving the window closes it (the page's blur), as a palette does.
--- ==============================================================================

local M = {}
local Logger = require("core.logger.engine.logger")
local SessionWindow = require("core.ui.ui.session_window")
local Session = require("hotstrings.engine.catalogue.palette_session")
local Ports = require("hotstrings.engine.catalogue.palette_ports")
local LOG = Session.APP_ID
-- The ANSI key codes of the digit row 1 to 9, in that order (Events.h).
local DIGIT_KEY_CODES = { 18, 19, 20, 21, 23, 22, 26, 28, 25 }
-- The hotstring engine whose live hotstrings the palette lists (M.init).
local _keymap = nil
-- The searches the up arrow recalls, for the session of Hammerspoon.
local _recall = { history = {} }
local window = SessionWindow.new({ app_id = Session.APP_ID, bridge = Session.BRIDGE_NAME, name = "hotstring palette",
	receive = "receiveHotstringPalette" })

--- The labels of the digit row on the active input source.
--- @return table|nil Nine labels, nil when a key has no character.
local function digit_labels()
	local labels = {}
	for index, code in ipairs(DIGIT_KEY_CODES) do
		local char = require("platform.input.keycodes").character_for(code)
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
	local described = _keymap.get_meta_description(id)
	if type(described) == "string" and described ~= "" then return described end
	return id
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
	return Ports.new({
		query = options.query,
		recall = _recall,
		clipboard = require("clipboard.adapters.clipboard"),
		mappings = _keymap.palette_mappings,
		category_label = category_label,
		keys = function() return { modifier = "meta", modifier_label = "⌘", digits = digit_labels() } end,
		insert = function(record) return insert_later(owner, record) end,
		open_editor = open_editor,
		pause = require("shortcuts.engine.timed_pause_owner").start,
	})
end

--- Hands the palette the hotstring engine, before the first opening.
--- @param keymap table hotstrings.engine.expander: palette_mappings(), get_meta_description(id).
function M.init(keymap)
	if type(keymap) ~= "table" or type(keymap.palette_mappings) ~= "function" then
		error("The hotstring palette needs the hotstring engine.", 2)
	end
	_keymap = keymap
end

--- Opens or focuses the palette window.
--- @param options table|nil { query? } The opening filter (« #category »).
--- @return boolean opened
function M.open(options)
	if _keymap == nil then
		Logger.error(LOG, "The palette cannot open: the hotstrings are not loaded.")
		return false
	end
	return window:open(function()
		local owner = { frontmost = require("platform.focus.running_application").frontmost() }
		owner.session = Session.new(ports(owner, options or {}))
		return owner
	end)
end

return M
