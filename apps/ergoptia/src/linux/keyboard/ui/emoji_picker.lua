--- keyboard/ui/emoji_picker.lua

--- ==============================================================================
--- BRIDGE HANDLER: Emoji Picker
--- DESCRIPTION:
--- The emoji picker on Linux: binds the shared session
--- (_shared/keyboard/engine/emoji_picker_session.lua) to the WebKit manager's
--- exact page epoch (core/ui/ui/session_window.lua). The emoji picked is typed
--- into the window the user came from, once the picker closed and gave the
--- focus back. Bridge name: "emoji_picker_bridge".
--- ==============================================================================

local Session = require("keyboard.engine.emoji_picker_session")
local Logger = require("core.logger.engine.shim")
local SessionWindow = require("core.ui.ui.session_window")

local LOG = Session.APP_ID
local window = SessionWindow.new({ app_id = Session.APP_ID, name = "emoji picker", receive = "receiveEmojiPicker" })
local M = SessionWindow.page(window, Session.BRIDGE_NAME)

--- The state file's path.
--- @return string
local function state_path()
	return require("settings.engine.paths").state(Session.STATE_FILE)
end

--- The names of the emojis in the user's language.
--- @return string
local function names()
	local locale = require("core.i18n.engine.i18n").get_locale()
	local path = require("core.fs.engine.paths").shared(Session.names_file(locale))
	return assert(require("core.fs.engine.file_head").read(path), "The names of the emojis are missing: " .. path .. ".")
end

--- Types an emoji at the destination retained when the picker opened.
--- @param publication table|nil
--- @param emoji string
--- @return boolean scheduled
local function insert_later(publication, emoji)
	if not publication then
		Logger.warn(LOG, "Insertion refused: no text destination was retained when the picker opened.")
		return false
	end
	local delay = require("core.timing.engine.timings").ms("ui", "hotstring_palette_insert_delay_ms") / 1000
	require("core.events.timer_scheduler").after(delay, function()
		Logger.start(LOG, "Typing the emoji picked…")
		if require("shortcuts.engine.manager").insert_text(emoji, publication) then Logger.success(LOG, "Emoji typed.")
		else Logger.warn(LOG, "The emoji could not be typed in the window the picker was opened from.") end
	end)
	return true
end

--- Opens the picker, or brings forward the one already open.
--- @return boolean opened
function M.open()
	return window:open(function()
		-- The window the user typed in, retained before the picker takes the focus.
		local publication = require("shortcuts.engine.manager").capture_text_destination()
		return { session = Session.new({
			read_state = function() return (require("core.fs.engine.file_head").read(state_path())) end,
			write_state = function(text)
				return require("core.fs.engine.private_file").replace(state_path(), text) == true
			end,
			names = names,
			insert = function(emoji) return insert_later(publication, emoji) end,
		}) }
	end)
end

return M
