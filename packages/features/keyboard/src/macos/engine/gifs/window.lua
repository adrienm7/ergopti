--- keyboard/engine/gifs/window.lua

--- ==============================================================================
--- MODULE: GIF Search Window (macOS)
--- DESCRIPTION:
--- Presents the shared page of the GIF search (common/ui/gif_search) and gives its
--- session (keyboard/engine/gifs/session.lua) what macOS has: the Keychain for the keys,
--- its network client, the pasteboard and the default browser.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Page = require("keyboard.engine.gifs.page")
local Session = require("keyboard.engine.gifs.session")
local SessionWindow = require("core.ui.ui.session_window")

local LOG = "keyboard.gifs"

-- How token_crypto.lua names an entry of the Keychain.
local KEYCHAIN_PREFIX = "keychain:"

local window = SessionWindow.new({ app_id = Session.APP_ID, bridge = Session.BRIDGE_NAME, receive = Session.RECEIVE,
	name = Session.NAME })

--- What this computer gives the session.
--- @param catalog table gif_sites.json.
--- @return table
local function system(catalog)
	local Keychain = require("ai.engine.api.token_crypto")
	local FileSystem = require("core.fs.adapters.file_system")
	local Http = require("core.network.adapters.http_client")
	local options = { timeout_ms = catalog.limits.timeout_ms }
	-- One client per purpose: a new search ends the last one, and no picture being copied.
	local clients = { search = Http.new(options), picture = Http.new(options) }
	local folder = assert(os.getenv("HOME"), "the GIF search needs HOME")
		.. "/" .. require("core.fs._generated.app_dirs").macos.support_relative
	return {
		folder = folder,
		write = function(path, text)
			return require("settings.engine.paths").ensure_dir(folder .. "/") == true and FileSystem.write(path, text)
		end,
		seal = function(name, key, done)
			Keychain.encrypt_async(catalog.key_entry .. name, key, function(ok, reference) done(ok and reference or nil) end)
		end,
		open = function(reference, done)
			Keychain.decrypt_async(reference, function(ok, key) done(ok and key or nil) end)
		end,
		erase = function(reference)
			Keychain.delete_async(reference:sub(#KEYCHAIN_PREFIX + 1), function(deleted, reason)
				if not deleted then Logger.warn(LOG, "A key of the GIF search stays in the Keychain: %s.", tostring(reason)) end
			end)
		end,
		fetch = function(purpose, address, done)
			clients[purpose].get(address, {}, function(result) done(result.status or 0, result.body) end)
		end,
		copy = function(bytes, kind) return require("clipboard.adapters.picture").copy(bytes, kind, catalog.picture_name) end,
		visit = require("core.ui.ui.builder").open_http_url,
	}
end

--- Opens the page, or brings forward the one already open.
--- @return boolean opened
M.open = Page.opener(window, { read = require("core.fs.adapters.file_system").read,
	shared = require("core.fs.engine.paths").shared }, system)

return M
