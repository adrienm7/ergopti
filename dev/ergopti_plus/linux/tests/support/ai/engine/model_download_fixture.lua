--- tests/support/ai/engine/model_download_fixture.lua

--- ==============================================================================
--- MODULE: Ollama Model Download Fixture
--- DESCRIPTION:
--- Loads ai.engine.local_servers.model_download over a scripted HTTP transport
--- and a recorded download window, without a network connection or a WebKit
--- window. restore() puts the replaced modules back.
--- ==============================================================================

local M = {}

local Doubles = require("tests.support.ai.engine.module_doubles").new("ai.engine.local_servers.model_download")
local replace = Doubles.replace

M.replace, M.restore = Doubles.replace, Doubles.restore

--- Loads the module over a scripted transport and download window.
--- @return table Download, table transport, table window, function shown
function M.load()
	local transport = { starts = {}, cancels = {} }
	local window = { updates = {}, completions = {}, session = 11 }
	local shown = nil
	-- The real bridge: a fake that accepted any operation hid that the real one
	-- knew no "pull", so every download failed before reaching Ollama.
	package.loaded["ai.engine.bridge"] = nil
	replace("core.network.adapters.http_client", {
		postStream = function(url, headers, body, opts, on_chunk, on_done)
			transport.starts[#transport.starts + 1] = {
				url = url, headers = headers, body = body, opts = opts,
				on_chunk = on_chunk, on_done = on_done,
			}
			return true
		end,
		cancel = function(owner)
			transport.cancels[#transport.cancels + 1] = owner
			return true
		end,
	})
	transport.owned_http = {}
	require("tests.support.owned_http_fixture").attach(package.loaded["core.network.adapters.http_client"], transport.owned_http)
	replace("updater.ui.download_window.bridge", {
		-- The real window refuses a session without a known kind; a model pull
		-- must name its own
		show = function(opts)
			shown = opts
			if window.during_show then window.during_show() end
			if opts.kind ~= "ollama_model" then return nil end
			return window.session
		end,
		update = function(...)
			window.updates[#window.updates + 1] = { ... }
			return true
		end,
		complete = function(...)
			if window.during_complete then window.during_complete() end
			if window.complete_refused or window.host_closed then return false end
			window.completions[#window.completions + 1] = { ... }
			return true
		end,
		focus = function(session_id) return session_id == window.session end,
		session_id = function() return window.session end,
		retire = function(session_id)
			window.retire_calls = (window.retire_calls or 0) + 1
			window.retired_session = session_id
			return not window.retire_refused and session_id == window.session
		end,
	})
	package.loaded["ai.engine.local_servers.model_download"] = nil
	return require("ai.engine.local_servers.model_download"), transport, window, function() return shown end
end

--- Runs one scenario over a fresh module and always restores the replaced ones.
--- @param scenario function Receives (Download, transport, window).
function M.run(scenario)
	local Download, transport, window = M.load()
	local ok, err = xpcall(function() scenario(Download, transport, window) end, debug.traceback)
	M.restore()
	if not ok then error(err, 0) end
end

return M
