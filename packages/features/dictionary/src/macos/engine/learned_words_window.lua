--- dictionary/engine/learned_words_window.lua

--- ==============================================================================
--- MODULE: Learned Words Window (macOS)
--- DESCRIPTION:
--- Presents the shared page of the learned words (_shared/ui/learned_words) and binds
--- it to the shared session (dictionary/engine/learned_session.lua). Works while
--- paused, as every configuration window does (EDD-1).
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Owner = require("dictionary.engine.learned_owner")
local Session = require("dictionary.engine.learned_session")
local SessionWindow = require("core.ui.ui.session_window")

local window = SessionWindow.new({ app_id = Session.APP_ID, bridge = Session.BRIDGE_NAME, receive = Session.RECEIVE,
	name = Session.NAME })

--- Asks for a file and writes the words there.
--- @param text string
--- @param done function How it ended.
local function export(text, done)
	local I18n = require("core.i18n.engine.i18n")
	local path = require("core.ui.adapters.file_panel").save_file(I18n.get("learned_words.export"),
		Owner.limits().export_file)
	if not path then return done(Session.CANCELLED) end
	done(require("core.fs.adapters.file_system").write(path, text) == true and Session.SAVED or Session.FAILED)
end

--- Whether a word typed is learned: the correction or the completion is on.
--- @return boolean
local function learning()
	local settings = require("dictionary.engine.dictionary_layer").settings()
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
