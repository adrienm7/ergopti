--- tests/unit/core/ui/editors/test_gif_search_window.lua

--- The search of GIFs and memes: the shared contract, and its window on Linux.
require("tests.lua.keyboard.gif_session_contract")
require("tests.lua.keyboard.gif_window_contract")({
	folder = "/state/ergopti",
	-- The manager opens a page only for the bridge its host names.
	bridge = function(_, window)
		return window.bridge_name == require("core.ui.ui.webkit_host").APP_BRIDGES.gif_search and window.bridge_name
	end,
	doubles = function(host)
		local real_read = require("core.fs.adapters.file_system").read
		return {
			["core.fs.adapters.file_system"] = { read = function(path)
				return path:find("gif_sites", 1, true) and real_read(path) or host.files[path]
			end },
			["core.fs.engine.private_file"] = { replace = function(path, text)
				host.files[path] = text
				return true
			end },
			["settings.engine.paths"] = { state = function() return "/state/ergopti/" end },
			["ai.engine.settings.api_token_store"] = {
				probe_lock_async = function(_, done) done(host.out_of_reach and "locked" or "open") end,
				store_async = function(entry, key, _, done)
					host.keys[entry] = key
					done("secret:" .. entry)
				end,
				lookup_many = function(references)
					return { [references[1]] = host.keys[references[1]:match("^secret:(.*)$")] }
				end,
				clear_async = function(reference, _, done)
					host.keys[reference:match("^secret:(.*)$")] = nil
					done(true)
				end,
			},
			["core.network.adapters.http_client"] = { get = function(address, _, options, done)
				assert(options.max_body_bytes > 0 and options.timeout_ms > 0, "every request is bounded")
				host.requests[#host.requests + 1] = { address, function(status, body) done({ status = status, body = body }) end }
			end },
			["apps.adapters.desktop_opener"] = { open = function(address, done)
				host.visited = address
				done({ ok = true })
			end },
		}
	end,
})
