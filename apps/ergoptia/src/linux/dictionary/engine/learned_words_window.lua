--- dictionary/engine/learned_words_window.lua

--- ==============================================================================
--- BRIDGE HANDLER: Learned Words (Linux)
--- DESCRIPTION:
--- Presents the shared page of the learned words (_shared/ui/learned_words) and binds
--- it to the shared session (dictionary/engine/learned_session.lua). Works while
--- paused, as every configuration window does (EDD-1).
--- ==============================================================================

local Page = require("dictionary.engine.learned_page")
local Session = require("dictionary.engine.learned_session")
local SessionWindow = require("core.ui.ui.session_window")

local window = SessionWindow.new({ app_id = Session.APP_ID, receive = Session.RECEIVE, name = Session.NAME })
-- The manager opens a page only for the bridge its host names.
local M = SessionWindow.page(window, Session.BRIDGE_NAME)

--- Opens the page, or brings forward the one already open.
--- @return boolean opened
M.open = Page.opener(window, {
	write = require("core.fs.adapters.file_system").write,
	read = require("core.fs.adapters.file_system").read_bounded,
	settings = function() return require("dictionary.engine.dictionary_settings").current() end,
	choose = function(title, name, on_path)
		local start = require("settings.engine.paths").home() .. "/" .. name
		require("core.ui.ui.async_dialog").choose_path(title, { save = true, start = start }, on_path)
	end,
	pick = function(title, on_path)
		local start = require("settings.engine.paths").home() .. "/"
		require("core.ui.ui.async_dialog").choose_path(title, { filter = "*.txt", start = start }, on_path)
	end,
})

return M
