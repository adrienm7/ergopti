--- dictionary/engine/learned_words_window.lua

--- ==============================================================================
--- MODULE: Learned Words Window (macOS)
--- DESCRIPTION:
--- Presents the shared page of the learned words (_shared/ui/learned_words) and binds
--- it to the shared session (dictionary/engine/learned_session.lua). Works while
--- paused, as every configuration window does (EDD-1).
--- ==============================================================================

local M = {}

local Page = require("dictionary.engine.learned_page")
local Session = require("dictionary.engine.learned_session")
local SessionWindow = require("core.ui.ui.session_window")

local window = SessionWindow.new({ app_id = Session.APP_ID, bridge = Session.BRIDGE_NAME, receive = Session.RECEIVE,
	name = Session.NAME })

--- Opens the page, or brings forward the one already open.
--- @return boolean opened
M.open = Page.opener(window, {
	write = require("core.fs.adapters.file_system").write,
	read = require("core.fs.adapters.file_system").read_bounded,
	settings = function() return require("dictionary.engine.dictionary_layer").settings() end,
	choose = function(title, name, on_path) on_path(require("core.ui.adapters.file_panel").save_file(title, name)) end,
	pick = function(title, on_path) on_path(require("core.ui.adapters.file_panel").choose_file(title, "words")) end,
})

return M
