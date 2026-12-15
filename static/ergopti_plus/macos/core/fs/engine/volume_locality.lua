--- core/fs/engine/volume_locality.lua

--- ==============================================================================
--- MODULE: Volume Locality
--- DESCRIPTION:
--- Decides whether a folder lives on a local volume or on a network one, as a
--- pure function over a volume table, so tests feed fake volumes.
---
--- FEATURES & RATIONALE:
--- 1. Hammerspoon has no FFI, so statfs's MNT_LOCAL flag is out of reach. The
---    mounted-volume table (hs.fs.volume.allVolumes) carries the Foundation key
---    NSURLVolumeIsLocalKey, which is the same answer: false for SMB, NFS, AFP
---    and WebDAV mounts.
--- 2. The folder belongs to the volume with the longest mount point that
---    prefixes it, after symlinks are resolved: ~/share pointing into
---    /Volumes/share is on the share.
--- 3. No guess: a volume without the key, or a folder no volume covers, is
---    "unknown" and never reported. iCloud Drive and Dropbox folders sit on the
---    local APFS volume and are therefore local.
--- ==============================================================================

local M = {}

M.LOCAL   = "local"
M.NETWORK = "network"
M.UNKNOWN = "unknown"

--- Removes trailing separators, keeping the root.
--- @param path string
--- @return string
local function trimmed(path)
	local value = path:gsub("/+$", "")
	if value == "" then return "/" end
	return value
end

--- Classifies the volume holding a folder.
--- @param path string Absolute folder path.
--- @param volumes table|nil { [mount_point] = { NSURLVolumeIsLocalKey = boolean, ... } }.
--- @param resolve function|nil Returns the symlink-free absolute path, or nil.
--- @return string locality M.LOCAL, M.NETWORK or M.UNKNOWN.
--- @return string|nil mount The mount point of the matching volume.
function M.classify(path, volumes, resolve)
	if type(path) ~= "string" or path:sub(1, 1) ~= "/" or type(volumes) ~= "table" then
		return M.UNKNOWN
	end
	local target = path
	if type(resolve) == "function" then
		local resolved = resolve(path)
		if type(resolved) == "string" and resolved:sub(1, 1) == "/" then target = resolved end
	end
	target = trimmed(target)
	local best, best_mount, best_length = nil, nil, -1
	for mount, info in pairs(volumes) do
		if type(mount) == "string" and mount:sub(1, 1) == "/" then
			local root = trimmed(mount)
			local covers = root == "/" or target == root or target:sub(1, #root + 1) == root .. "/"
			if covers and #root > best_length then
				best, best_mount, best_length = info, mount, #root
			end
		end
	end
	if type(best) ~= "table" then return M.UNKNOWN end
	local is_local = best.NSURLVolumeIsLocalKey
	if is_local == false then return M.NETWORK, best_mount end
	if is_local == true then return M.LOCAL, best_mount end
	return M.UNKNOWN, best_mount
end

return M
