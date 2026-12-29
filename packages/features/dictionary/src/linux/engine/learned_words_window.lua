--- dictionary/engine/learned_words_window.lua

--- ==============================================================================
--- BRIDGE HANDLER: Learned Words (Linux)
--- DESCRIPTION:
--- Presents the shared page of the learned words (_shared/ui/learned_words) and binds
--- it to the shared session (dictionary/engine/learned_session.lua). Works while
--- paused, as every configuration window does (EDD-1).
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local Owner = require("dictionary.engine.learned_owner")
local Session = require("dictionary.engine.learned_session")
local SessionWindow = require("core.ui.ui.session_window")

local window = SessionWindow.new({ app_id = Session.APP_ID, receive = Session.RECEIVE, name = Session.NAME })
-- The manager opens a page only for the bridge its host names.
local M = SessionWindow.page(window, Session.BRIDGE_NAME)

--- Asks for a file and writes the words there.
--- @param text string
--- @param done function How it ended.
local function export(text, done)
	local I18n = require("core.i18n.engine.i18n")
	local start = require("settings.engine.paths").home() .. "/" .. Owner.limits().export_file
	require("core.ui.ui.async_dialog").choose_path(I18n.get("learned_words.export"), { save = true, start = start },
		function(path)
			if not path then return done(Session.CANCELLED) end
			done(require("core.fs.adapters.file_system").write(path, text) == true and Session.SAVED or Session.FAILED)
		end)
end

--- Whether a word typed is learned: the correction or the completion is on.
--- @return boolean
local function learning()
	local settings = require("dictionary.engine.dictionary_settings").current()
	return settings.autocorrect or settings.completion
end

--- Opens the page, or brings forward the one already open.
--- @return boolean opened
function M.open()
	if not Owner.is_initialized() then
		Logger.warn(Session.APP_ID, "The learned words are not started yet: their window stays closed.")
		return false
	end
	return window:open(function()
		local owner = {}
		owner.session = Session.new({ owner = Owner, limits = Owner.limits(), learning = learning, export = export,
			push = function(state) window:send(owner, state) end })
		return owner
	end)
end

return M
