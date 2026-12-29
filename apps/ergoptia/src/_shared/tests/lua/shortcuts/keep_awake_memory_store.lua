--- _shared/tests/lua/shortcuts/keep_awake_memory_store.lua

--- ==============================================================================
--- MODULE: In-Memory Anti-Sleep Store Ports
--- DESCRIPTION:
--- The library store's ports over w.files, shared by the contracts of the store
--- and of its window. A contract replaces the ports it records or breaks.
--- ==============================================================================

local M = {}

local Json = require("core.text.engine.json")

--- @param shared function Resolves a path under _shared/.
--- @param w table The world: files by path.
--- @param replaced table Ports replaced.
--- @return table ports
function M.ports(shared, w, replaced)
	local ports = {
		os_name = "linux", separator = "/",
		read_shared = function(relative)
			local handle = assert(io.open(shared(relative), "rb"))
			local text = handle:read("*a")
			handle:close()
			return assert(Json.decode(text))
		end,
		config_dir = function() return "/cfg" end,
		exists = function(path) return w.files[path] ~= nil end,
		read = function(path) return w.files[path] or nil end,
		ensure_dirs = function() return true end,
		write_atomic = function(path, text) w.files[path] = text; return true end,
		encode = Json.encode, decode = Json.decode, text = function(key) return key end, log = function() end,
		unavailable_reason = function() end, problems = function() return {} end, clicks = function() return 0 end,
	}
	for name, port in pairs(replaced) do ports[name] = port end
	return ports
end

return M
