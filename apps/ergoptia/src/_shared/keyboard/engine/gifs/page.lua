--- keyboard/engine/gifs/page.lua

--- ==============================================================================
--- MODULE: GIF Search Window
--- DESCRIPTION:
--- Opens the page of the search of GIFs and memes (_shared/ui/gif_search) on macOS and
--- Linux, over what each system gives: its window, its key store, its network client,
--- its clipboard and its browser. The choices are a private file of this computer, not
--- a setting: a configuration shared or saved elsewhere never names a key.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")
local Session = require("keyboard.engine.gifs.session")

local LOG = "keyboard.gifs"

-- What a system gives the session as it is.
local SYSTEM_PORTS = { "seal", "open", "erase", "fetch", "copy", "visit" }

--- What the file of the choices holds; nil when there is none or when it is damaged.
--- @param text string|nil
--- @return table|nil
local function choices_in(text)
	if text == nil then return nil end
	local decoded, choices = pcall(Json.decode, text)
	if decoded and type(choices) == "table" then return choices end
	Logger.warn(LOG, "The choices of the GIF search are damaged: the search starts off again.")
	return nil
end

--- @param window table core/ui/ui/session_window.
--- @param files table { read = function(path) -> text|nil, shared = function(relative) -> path }
--- @param system function system(catalog) -> { folder = where the choices are kept,
---   write = function(path, text) -> boolean,
---   seal, open, erase, fetch, copy, visit = session.lua's ports }
--- @return function open() -> boolean opened, or the open window brought forward
function M.opener(window, files, system)
	return function()
		return window:open(function()
			local catalog = Json.decode(assert(files.read(files.shared("keyboard/data/gif_sites.json")),
				"gif_sites.json missing"))
			local host, owner = system(catalog), {}
			local path = host.folder .. "/" .. catalog.file
			local ports = {
				catalog = catalog,
				load = function() return choices_in(files.read(path)) end,
				save = function(choices) return host.write(path, Json.encode(choices)) == true end,
				language = function() return require("core.i18n.engine.i18n").get_locale() end,
				push = function(state) window:send(owner, state) end,
			}
			for _, name in ipairs(SYSTEM_PORTS) do ports[name] = host[name] end
			owner.session = Session.new(ports)
			return owner
		end)
	end
end

return M
