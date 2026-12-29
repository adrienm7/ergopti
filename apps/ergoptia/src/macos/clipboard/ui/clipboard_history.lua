--- clipboard/ui/clipboard_history.lua

--- ==============================================================================
--- MODULE: Clipboard History Window (macOS)
--- DESCRIPTION:
--- The window of the clipboard history: presents the shared page
--- (_shared/ui/clipboard_history) in an owned WebView, and gives what both Lua
--- drivers share (_shared/clipboard/engine/history_window.lua) the macOS way to
--- copy, to paste and to give the focus back.
---
--- FEATURES & RATIONALE:
--- 1. A text is inserted as a hotstring is: typed or pasted by the application's
---    own rule, the clipboard given back. A picture is put on the clipboard, where
---    it stays, then pasted with ⌘V: nothing else inserts one.
--- 2. What is pasted or copied from the history is a write of this process, which
---    the watcher passes over: the history does not record itself.
--- 3. The history may still be opening when the window shows: the page hears of
---    each change, once per turn of the run loop.
--- ==============================================================================

local M = {}

local Clipboard = require("clipboard.adapters.clipboard")
local Logger = require("core.logger.engine.logger")
local HistoryWindow = require("clipboard.engine.history_window")
local Owner = require("clipboard.engine.history_owner")
local Pasteboard = require("clipboard.adapters.history_pasteboard")
local RunningApplication = require("platform.focus.running_application")
local Session = require("clipboard.engine.page_session")
local SessionWindow = require("core.ui.ui.session_window")
local TimerScheduler = require("core.events.timer_scheduler")

-- The ANSI key codes of the digit row 1 to 9, in that order (Events.h).
local DIGIT_KEY_CODES = { 18, 19, 20, 21, 23, 22, 26, 28, 25 }

local window = SessionWindow.new({ app_id = Session.APP_ID, bridge = Session.BRIDGE_NAME, name = "clipboard history",
	receive = "receiveClipboardHistory" })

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

--- Puts content on the clipboard, to stay there.
--- @param content table { text } or { picture, mime }
--- @return boolean written
local function copy(content)
	if content.picture then return Pasteboard.write_picture(content.picture) end
	return (Clipboard.write(content.text)) == true
end

--- Inserts content where the keyboard is.
--- @param content table
--- @return boolean inserted
local function insert(content)
	if content.text then return require("hotstrings.engine.expander.utils").emit_text(content.text) ~= false end
	return copy(content) and require("platform.input.synthetic_input").emit_key_stroke({ "cmd" }, "v", 0) == true
end

--- Opens or focuses the window.
--- @return boolean opened
M.open = HistoryWindow.opener({
	window = window, owner = Owner, logger = Logger,
	later = function(seconds, fn) return (select(2, TimerScheduler.after(seconds, fn))) == true end,
	destination = RunningApplication.frontmost,
	insert = insert, copy = copy,
	keys = function() return { modifier = "meta", modifier_label = "⌘", digits = digit_labels() } end,
	base64 = Pasteboard.base64,
	close = function(owner) window:close(owner) end,
	-- The paste waits until the application is in front again.
	give_focus_back = function(app) pcall(app.activate, app) end,
})

--- Closes the window, when it is open.
--- @return boolean closed
function M.close()
	return window:dismiss()
end

return M
