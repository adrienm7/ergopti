--- keyboard/ui/emoji_picker.lua

--- ==============================================================================
--- MODULE: Emoji Picker Window
--- DESCRIPTION:
--- The emoji picker on macOS: presents the shared page
--- (common/ui/emoji_picker) in an owned WebView and binds it to the shared
--- session (common/keyboard/engine/emoji_picker_session.lua). The emoji picked
--- is typed into the application the user came from, once the picker closed and
--- that application is frontmost again.
--- ==============================================================================

local M = {}
local Session = require("keyboard.engine.emoji_picker_session")
local Logger = require("core.logger.engine.logger")
local SessionWindow = require("core.ui.ui.session_window")
local RunningApplication = require("platform.focus.running_application")

local LOG = Session.APP_ID
local window = SessionWindow.new({ app_id = Session.APP_ID, bridge = Session.BRIDGE_NAME, name = "emoji picker",
	receive = "receiveEmojiPicker" })

--- The state file, in the application's support folder of this Mac.
--- @return string
local function state_path()
	local home = os.getenv("HOME")
	if type(home) ~= "string" or home:sub(1, 1) ~= "/" then error("The emoji picker needs an absolute HOME.") end
	return require("core.fs.engine.native_path").with_trailing_separator(home)
		.. require("core.fs._generated.app_dirs").macos.support_relative .. "/" .. Session.STATE_FILE
end

--- The names of the emojis in the user's language.
--- @return string
local function names()
	local locale = require("core.i18n.engine.i18n").get_locale()
	local path = require("core.fs.engine.paths").shared(Session.names_file(locale))
	return assert(require("core.fs.engine.file_head").read(path), "The names of the emojis are missing: " .. path .. ".")
end

--- Types an emoji into the application the picker was opened from.
--- @param app userdata|nil
--- @param emoji string
--- @return boolean scheduled
local function insert_later(app, emoji)
	if app == nil then
		Logger.warn(LOG, "Insertion refused: no application was frontmost when the picker opened.")
		return false
	end
	pcall(app.activate, app)
	local delay = require("core.timing.engine.timings").ms("ui", "hotstring_palette_insert_delay_ms") / 1000
	require("core.events.timer_scheduler").after(delay, function()
		Logger.start(LOG, "Typing the emoji picked…")
		local ok, typed = pcall(require("hotstrings.engine.expander.utils").emit_text, emoji)
		if ok and typed ~= false then Logger.success(LOG, "Emoji typed.")
		else Logger.warn(LOG, "The emoji could not be typed: %s.", tostring(typed)) end
	end)
	return true
end

--- Opens or focuses the picker.
--- @return boolean opened
function M.open()
	return window:open(function()
		-- The application the user typed in, retained before the picker takes the focus.
		local app = RunningApplication.frontmost()
		return { session = Session.new({
			read_state = function() return (require("core.fs.engine.file_head").read(state_path())) end,
			write_state = function(text) return require("core.fs.adapters.file_system").write(state_path(), text) == true end,
			names = names,
			insert = function(emoji) return insert_later(app, emoji) end,
		}) }
	end)
end

return M
