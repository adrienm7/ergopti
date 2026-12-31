--- tests/unit/keyboard/test_gif_search_window.lua

--- The search of GIFs and memes: the shared contract, and its window on macOS.
require("tests.lua.keyboard.gif_session_contract")

local FOLDER = os.getenv("HOME") .. "/" .. require("core.fs._generated.app_dirs").macos.support_relative

require("tests.lua.keyboard.gif_window_contract")({
	folder = FOLDER,
	bridge = function(host) return host.spec.bridge end,
	doubles = function(host)
		local real_read = require("core.fs.adapters.file_system").read
		return {
			["core.fs.adapters.file_system"] = {
				read = function(path) return path:find("gif_sites", 1, true) and real_read(path) or host.files[path] end,
				write = function(path, text)
					host.files[path] = text
					return true
				end,
			},
			["settings.engine.paths"] = { ensure_dir = function() return true end },
			["ai.engine.api.token_crypto"] = {
				encrypt_async = function(entry, key, done)
					if host.out_of_reach then return done(false) end
					host.keys[entry] = key
					done(true, "keychain:" .. entry)
				end,
				decrypt_async = function(reference, done)
					local key = host.keys[reference:match("^keychain:(.*)$")]
					done(key ~= nil, key)
				end,
				delete_async = function(entry, done)
					host.keys[entry] = nil
					done(true)
				end,
			},
			["core.network.adapters.http_client"] = { new = function(options)
				assert(options.timeout_ms > 0, "every request ends")
				return { get = function(address, _, done)
					host.requests[#host.requests + 1] = { address, function(status, body) done({ status = status, body = body }) end }
				end }
			end },
			["core.ui.ui.builder"] = { open_http_url = function(address) host.visited = address end },
		}
	end,
})
