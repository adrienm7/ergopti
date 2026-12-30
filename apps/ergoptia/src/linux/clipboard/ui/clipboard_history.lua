--- clipboard/ui/clipboard_history.lua

--- ==============================================================================
--- BRIDGE HANDLER: Clipboard History
--- DESCRIPTION:
--- The window of the history of copies on Linux: binds what both Lua drivers share
--- (clipboard/engine/history_window.lua) to the WebKit manager's exact page epoch
--- (core/ui/ui/session_window.lua). What is chosen goes into the window the user
--- came from, once this one closed and gave the focus back.
--- Bridge name: "clipboard_history_bridge"
---
--- FEATURES & RATIONALE:
--- 1. A text goes through the driver's usual insertion, typed or pasted as each
---    application needs, and the clipboard is given back after it.
--- 2. A picture can only be pasted: it is put on the clipboard and stays there.
---    The history knows this write as the driver's own.
--- 3. A locked session is shown nothing: the window does not open, and closes.
--- ==============================================================================

local M = {}

local Clipboard = require("clipboard.adapters.clipboard")
local Logger = require("core.logger.engine.shim")
local HistoryWindow = require("clipboard.engine.history_window")
local Owner = require("clipboard.engine.history_owner")
local Session = require("clipboard.engine.page_session")
local SessionWindow = require("core.ui.ui.session_window")
local TimerScheduler = require("core.events.timer_scheduler")

M.bridge_name = Session.BRIDGE_NAME

-- The keys the page binds to 1 to 9: Ctrl on Linux, as in every GTK app.
local KEYS = { modifier = "ctrl", modifier_label = "Ctrl+" }

local window = SessionWindow.new({ app_id = Session.APP_ID, name = "clipboard history", receive = "receiveClipboardHistory" })

--- Puts what was chosen on the clipboard, to stay there.
--- @param content table { text } or { picture, mime }
--- @return boolean written
local function copy(content)
	if content.picture then return Clipboard.write_picture(content.picture, content.mime) end
	return Clipboard.write(content.text) == true
end

--- Puts what was chosen where the user was.
--- @param content table
--- @param publication table The destination retained when the window opened.
--- @return boolean inserted
local function insert(content, publication)
	if content.text then return require("shortcuts.engine.manager").insert_text(content.text, publication) end
	return copy(content) and require("gestures.engine.combo_emitter").press("ctrl+v", publication) == true
end

--- Closes the page of a session that ended by itself.
local function close_page()
	local manager = package.loaded["core.ui.ui.webview_manager"]
	return manager ~= nil and manager.hide(Session.APP_ID) == true
end

--- Opens the history, or brings forward the window already open.
--- @return boolean opened
M.open = HistoryWindow.opener({
	window = window, owner = Owner, logger = Logger,
	later = function(seconds, fn) return TimerScheduler.after(seconds, fn).armed ~= false end,
	-- The window the user copied for, retained before this one takes the focus.
	destination = function() return require("shortcuts.engine.manager").capture_text_destination() end,
	insert = insert, copy = copy, close = close_page,
	keys = function() return KEYS end,
	base64 = function(bytes) return (require("core.network.engine.openssl_cipher").encode_base64(bytes)) or "" end,
})

--- Closes the window, when it is open.
--- @return boolean closed
function M.close()
	return window:is_open() and close_page()
end

--- Handles only messages from the currently owned native page.
--- @param payload any Page message.
--- @param _state table|nil Unused daemon state.
--- @param context table Native manager context with epoch and close capability.
function M.on_message(payload, _state, context)
	window:on_message(payload, context)
end

--- Retires only the session belonging to the closed page.
--- @param epoch number Closed native page epoch.
function M.on_window_closed(epoch)
	window:on_window_closed(epoch)
end

--- Test seam: forgets the session.
function M._reset() window:reset() end

return M
