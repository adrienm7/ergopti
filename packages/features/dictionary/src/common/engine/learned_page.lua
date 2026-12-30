--- dictionary/engine/learned_page.lua

--- ==============================================================================
--- MODULE: Learned Words, Their Window
--- DESCRIPTION:
--- Opens the page of the learned words (_shared/ui/learned_words) on macOS and Linux,
--- and writes or reads the file of words. Each system gives its window, its file dialog and
--- the switches of its dictionary layer.
--- ==============================================================================

local M = {}

local Choices = require("dictionary.engine.choices")
local Logger = require("core.logger.engine.shim")
local Owner = require("dictionary.engine.learned_owner")
local Session = require("dictionary.engine.learned_session")
local Utf8 = require("core.lifecycle.engine.compat.utf8")

--- @param window table core/ui/ui/session_window.
--- @param host table { write = function(path, text) -> boolean, settings = function() -> the leaves of hotstrings.dictionary,
---   read = function(path, most_bytes) -> text|nil, "ok"|"too_large"|…,
---   choose = function(title, name, on_path(path|nil)) asks where to write a file,
---   pick = function(title, on_path(path|nil)) asks for a text file to read }
--- @return function open() -> boolean opened, or the open window brought forward
function M.opener(window, host)
	local function export(text, done)
		local title = require("core.i18n.engine.i18n").get("learned_words.export")
		host.choose(title, Owner.limits().export_file, function(path)
			if not path then return done(Session.CANCELLED) end
			done(host.write(path, text) == true and Session.SAVED or Session.FAILED)
		end)
	end
	local function import(done)
		local title = require("core.i18n.engine.i18n").get("learned_words.import")
		host.pick(title, function(path)
			if not path then return done(Session.CANCELLED) end
			local text, status = host.read(path, Owner.limits().import_most_bytes)
			if type(text) ~= "string" then return done(status == "too_large" and Session.TOO_BIG or Session.FAILED) end
			if not Utf8.len(text) then return done(Session.NOT_TEXT) end
			done(Session.READ, text)
		end)
	end
	local function learning() return Choices.learns(host.settings()) end
	return function()
		if not Owner.is_initialized() then
			Logger.warn(Session.APP_ID, "The learned words are not started yet: their window stays closed.")
			return false
		end
		return window:open(function()
			local owner = {}
			owner.session = Session.new({ owner = Owner, limits = Owner.limits(), learning = learning, export = export, import = import,
				push = function(state) window:send(owner, state) end })
			return owner
		end)
	end
end

return M
