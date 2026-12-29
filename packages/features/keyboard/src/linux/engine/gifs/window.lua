--- keyboard/engine/gifs/window.lua

--- ==============================================================================
--- BRIDGE HANDLER: GIF Search (Linux)
--- DESCRIPTION:
--- Presents the shared page of the GIF search (_shared/ui/gif_search) and gives its
--- session (keyboard/engine/gifs/session.lua) what Linux has: the Secret Service for the
--- keys, the managed network client, the clipboard and the browser of the desktop.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local Page = require("keyboard.engine.gifs.page")
local Session = require("keyboard.engine.gifs.session")
local SessionWindow = require("core.ui.ui.session_window")

local LOG = "keyboard.gifs"

local window = SessionWindow.new({ app_id = Session.APP_ID, receive = Session.RECEIVE, name = Session.NAME })
-- The manager opens a page only for the bridge its host names.
local M = SessionWindow.page(window, Session.BRIDGE_NAME)

--- What this computer gives the session.
--- @param catalog table gif_sites.json.
--- @return table
local function system(catalog)
	local Http = require("core.network.adapters.http_client")
	local Store = require("ai.engine.settings.api_token_store")
	local store_timeout_ms = require("core.timing.engine.timings").ms("keystats", "vault_store_timeout_ms")
	--- Runs an action only when the store answers without a password prompt.
	local function when_open(action, done)
		Store.probe_lock_async(store_timeout_ms, function(state)
			if state ~= "locked" and state ~= "none" then return action() end
			Logger.warn(LOG, "The keys of the GIF search are out of reach: the Secret Service is %s.", state)
			done(nil)
		end)
	end
	return {
		folder = require("settings.engine.paths").state(""):gsub("/+$", ""),
		write = require("core.fs.engine.private_file").replace,
		seal = function(name, key, done)
			when_open(function() Store.store_async(catalog.key_entry .. name, key, store_timeout_ms, done) end, done)
		end,
		open = function(reference, done)
			when_open(function() done(Store.lookup_many({ reference })[reference]) end, done)
		end,
		erase = function(reference)
			Store.clear_async(reference, store_timeout_ms, function(cleared, reason)
				if not cleared then Logger.warn(LOG, "A key of the GIF search stays in the Secret Service: %s.", tostring(reason)) end
			end)
		end,
		fetch = function(purpose, address, done)
			Http.get(address, {}, { owner = "gifs_" .. purpose, timeout_ms = catalog.limits.timeout_ms,
				max_body_bytes = catalog.limits.bytes[purpose], failure_log_level = "info" },
				function(result) done(result.status or 0, result.body) end)
		end,
		copy = function(bytes, kind) return require("clipboard.adapters.picture").copy(bytes, kind, catalog.picture_name) end,
		visit = function(address)
			require("apps.adapters.desktop_opener").open(address, function(opened)
				if not opened then Logger.warn(LOG, "The page of a site could not be opened.") end
			end)
		end,
	}
end

--- Opens the page, or brings forward the one already open.
--- @return boolean opened
M.open = Page.opener(window, { read = require("core.fs.adapters.file_system").read,
	shared = require("core.fs.engine.paths").shared }, system)

return M
