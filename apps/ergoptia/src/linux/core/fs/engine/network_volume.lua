--- core/fs/engine/network_volume.lua

--- ==============================================================================
--- MODULE: Network Volume Classifier (Linux)
--- DESCRIPTION:
--- Tells whether a folder lives on a network filesystem, from the kernel's
--- filesystem magic (statfs f_type) and, for FUSE, the mount table.
---
--- FEATURES & RATIONALE:
--- 1. Why it matters. The daemon reads and writes the configuration folder on
---    the same thread that reads the keyboard, so on a network share every
---    file call costs a round trip (5 to 30 ms over Wi-Fi). A Windows tester's
---    typing lag went away once his folder left a share; the user is told.
--- 2. The magic numbers are the kernel's own (include/uapi/linux/magic.h and
---    the filesystems' sources) and live in this one table.
--- 3. FUSE is ambiguous: ntfs-3g or a local overlay is FUSE too. A FUSE magic
---    counts as remote only when the longest mount-point prefix of the folder
---    in /proc/self/mountinfo names one of the network FUSE types.
--- 4. classify() is pure: statfs and mountinfo come in as values, so tests feed
---    any result. inspect() is the native shell around it, with injectable
---    ports, as ai/engine/ollama/install_files.lua reads free space.
--- ==============================================================================

local M = {}




-- =====================================
-- =====================================
-- ======= 1/ Constants ================
-- =====================================
-- =====================================

--- statfs f_type of the network filesystems, by name.
M.REMOTE_MAGIC = {
	nfs = 0x6969,
	smb = 0x517B,
	cifs = 0xFF534D42,
	smb2 = 0xFE534D42,
	v9fs = 0x01021997,
	afs = 0x5346414F,
	ceph = 0xC36400,
	coda = 0x73757245,
	ncp = 0x564C,
}

--- statfs f_type of every FUSE filesystem.
M.FUSE_MAGIC = 0x65735546

--- mountinfo fstype of the FUSE filesystems that reach a remote host.
M.REMOTE_FUSE_TYPES = {
	["fuse.sshfs"] = true,
	["fuse.rclone"] = true,
	["fuse.s3fs"] = true,
	["fuse.gcsfuse"] = true,
	["fuse.curlftpfs"] = true,
}

-- f_type is a signed word on 32-bit kernels: a magic above 0x7FFFFFFF arrives negative.
local WORD = 4294967296

-- Magic → name, derived from the table above.
local NAME_OF_MAGIC = {}
for name, magic in pairs(M.REMOTE_MAGIC) do NAME_OF_MAGIC[magic] = name end




-- =====================================
-- =====================================
-- ======= 2/ Mount table ==============
-- =====================================
-- =====================================

--- Decodes the octal escapes (\040 for a space) of a mountinfo path field.
--- @param field string
--- @return string
local function unescape(field)
	return (field:gsub("\\(%d%d%d)", function(octal) return string.char(tonumber(octal, 8)) end))
end

--- Whether `mount_point` is `path` or one of its ancestors, component-wise.
--- @param mount_point string
--- @param path string
--- @return boolean
local function contains(mount_point, path)
	if mount_point == "/" then return true end
	if path == mount_point then return true end
	return path:sub(1, #mount_point + 1) == mount_point .. "/"
end

--- The filesystem type of the mount that holds `path`: the entry whose mount
--- point is its longest prefix, the later one when two are stacked.
--- @param mountinfo string Contents of /proc/self/mountinfo.
--- @param path string Absolute, resolved path.
--- @return string|nil fstype
function M.mount_fstype(mountinfo, path)
	if type(mountinfo) ~= "string" or type(path) ~= "string" then return nil end
	local best, best_length = nil, -1
	for line in mountinfo:gmatch("[^\n]+") do
		-- Field 5 is the mount point; the fstype follows the " - " separator.
		local mount_point = line:match("^%S+ %S+ %S+ %S+ (%S+)")
		local fstype = line:match(" %- (%S+)")
		if mount_point and fstype then
			mount_point = unescape(mount_point)
			if contains(mount_point, path) and #mount_point >= best_length then
				best, best_length = fstype, #mount_point
			end
		end
	end
	return best
end




-- =====================================
-- =====================================
-- ======= 3/ Classification ===========
-- =====================================
-- =====================================

--- Classifies a folder from its statfs result and the mount table.
--- @param statfs table Result of fs_statfs ({ type = f_type, ... }).
--- @param mountinfo string|nil Contents of /proc/self/mountinfo (read only for FUSE).
--- @param path string Absolute, resolved folder path.
--- @return table|nil verdict { network = boolean, kind = string|nil }
--- @return string|nil reason Why nothing could be decided.
function M.classify(statfs, mountinfo, path)
	if type(statfs) ~= "table" or type(statfs.type) ~= "number" then return nil, "no filesystem type" end
	local magic = statfs.type
	if magic < 0 then magic = magic + WORD end
	local name = NAME_OF_MAGIC[magic]
	if name then return { network = true, kind = name } end
	if magic ~= M.FUSE_MAGIC then return { network = false } end
	local fstype = M.mount_fstype(mountinfo, path)
	if fstype == nil then return nil, "no mount entry for a FUSE folder" end
	if M.REMOTE_FUSE_TYPES[fstype] then return { network = true, kind = fstype } end
	return { network = false, kind = fstype }
end

--- Reads the native facts and classifies `path`.
--- @param path string Absolute folder path.
--- @param ports table|nil { statfs = fn(path) -> table|nil, err, realpath = fn(path)
---   -> string|nil, read_mountinfo = fn() -> string|nil }; luv and /proc by default.
--- @return table|nil verdict See classify().
--- @return string|nil reason
function M.inspect(path, ports)
	if type(path) ~= "string" or path:sub(1, 1) ~= "/" then return nil, "not an absolute path" end
	ports = ports or {}
	local statfs, realpath, read_mountinfo = ports.statfs, ports.realpath, ports.read_mountinfo
	if not statfs or not realpath then
		local loaded, uv = pcall(require, "luv")
		if not loaded or type(uv.fs_statfs) ~= "function" then return nil, "fs_statfs is unavailable" end
		statfs = statfs or function(target) return uv.fs_statfs(target) end
		realpath = realpath or function(target) return uv.fs_realpath(target) end
	end
	read_mountinfo = read_mountinfo or function()
		local handle = io.open("/proc/self/mountinfo", "rb")
		if not handle then return nil end
		local text = handle:read("*a")
		handle:close()
		return text
	end
	local resolved_ok, resolved = pcall(realpath, path)
	local target = resolved_ok and type(resolved) == "string" and resolved or path
	local called, result, detail = pcall(statfs, target)
	if not called or type(result) ~= "table" then
		return nil, "statfs refused: " .. tostring(called and detail or result)
	end
	local magic = result.type
	local mountinfo = nil
	if type(magic) == "number" and magic == M.FUSE_MAGIC then
		local read_ok, text = pcall(read_mountinfo)
		mountinfo = read_ok and text or nil
	end
	return M.classify(result, mountinfo, target)
end

return M
