--- dictionary/engine/learned_page.lua

--- ==============================================================================
--- MODULE: Learned Words, Their Window
--- DESCRIPTION:
--- Opens the page of the learned words (_shared/ui/learned_words) on macOS and Linux,
--- and writes the file of an export. Each system gives its window, its file dialog and
--- the switches of its dictionary layer.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Owner = require("dictionary.engine.learned_owner")
local Session = require("dictionary.engine.learned_session")

--- @param window table core/ui/ui/session_window.
--- @param host table { write = function(path, text) -> boolean, settings = function() -> { autocorrect, completion, learn },
---   choose = function(title, name, on_path(path|nil)) asks for a file }
--- @return function open() -> boolean opened, or the open window brought forward
function M.opener(window, host)
	local function export(text, done)
		local title = require("core.i18n.engine.i18n").get("learned_words.export")
		host.choose(title, Owner.limits().export_file, function(path)
			if not path then return done(Session.CANCELLED) end
			done(host.write(path, text) == true and Session.SAVED or Session.FAILED)
		end)
	end
	-- A word typed is learned while its own switch is on, and the correction or the completion.
	local function learning()
		local settings = host.settings()
		return settings.learn and (settings.autocorrect or settings.completion)
	end
	return function()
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
end

return M
