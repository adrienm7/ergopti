--- core/fs/adapters/volumes.lua

--- ==============================================================================
--- MODULE: Mounted Volumes Adapter
--- DESCRIPTION:
--- The native reads behind core/fs/engine/volume_locality.lua: the mounted
--- volume table and symlink resolution. Each read can wait on a network mount,
--- so callers run it at startup or after a settings change, never per key.
--- ==============================================================================

local M = {}

local hs = hs

--- The mounted volumes with their Foundation resource keys.
--- @return table|nil volumes { [mount_point] = info }, nil when unavailable.
--- @return string|nil detail Native refusal.
function M.all_volumes()
	local ok, volumes = pcall(function() return hs.fs.volume.allVolumes() end)
	if not ok then return nil, tostring(volumes) end
	if type(volumes) ~= "table" then return nil, "volume table unavailable" end
	return volumes
end

--- The absolute, symlink-free spelling of an existing path.
--- @param path string Absolute path.
--- @return string|nil resolved
function M.resolve(path)
	local ok, resolved = pcall(hs.fs.pathToAbsolute, path)
	if ok and type(resolved) == "string" then return resolved end
	return nil
end

return M
