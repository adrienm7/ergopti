--- core/fs/engine/private_file.lua

--- ==============================================================================
--- MODULE: Private Durable File (Linux)
--- DESCRIPTION:
--- Writes the small files that hold a secret or the only copy of a key: the
--- remote API entries and the metrics vault. Readable by their owner alone from
--- the first byte, on disk before the call returns, and replaced by a rename.
---
--- FEATURES & RATIONALE:
--- 1. open(2) with O_CREAT | O_EXCL and mode 0600: no moment exists where the
---    umask leaves the file readable by others, and no file is adopted.
--- 2. fsync before the rename, then on the folder: a rename alone can reach the
---    disk before the bytes, and a power cut then leaves an empty file.
--- 3. The FFI is loaded at the first write, not with the module: it exists only
---    under LuaJIT, the daemon's interpreter.
--- ==============================================================================

local M = {}

local NativePath = require("core.fs.engine.native_path")

local PRIVATE_MODE = tonumber("600", 8)
local O_RDONLY = 0
local CREATE_NEW = 193 -- O_WRONLY + O_CREAT + O_EXCL

local _libc = nil

--- The libc primitives. Names of this module alone: evdev_reader and uinput_writer declare
--- open() without its mode argument, and a second declaration of the same name
--- is refused. They are declared once: LuaJIT keeps 65536 C types for the whole
--- process and frees none, so a declaration at each write fills the table and
--- every later write of a key is refused until the driver restarts.
--- @return ffi.namespace*
local function libc()
	if _libc then return _libc end
	local ffi = require("ffi")
	ffi.cdef([[
		int ergopti_private_file_open(const char *pathname, int flags, int mode) __asm__("open");
		long ergopti_private_file_write(int fd, const void *buf, unsigned long count) __asm__("write");
		int ergopti_private_file_close(int fd) __asm__("close");
		int ergopti_private_file_fsync(int fd) __asm__("fsync");
	]])
	_libc = ffi.C
	return _libc
end

--- Creates a new private file and waits until its bytes are on disk.
--- @param path string A path that does not exist.
--- @param text string
--- @return boolean ok, string|nil reason
function M.create(path, text)
	local C = libc()
	local fd = C.ergopti_private_file_open(path, CREATE_NEW, PRIVATE_MODE)
	if fd < 0 then return false, "cannot create " .. path end
	local written = tonumber(C.ergopti_private_file_write(fd, text, #text))
	local synced = C.ergopti_private_file_fsync(fd)
	local closed = C.ergopti_private_file_close(fd)
	if written ~= #text or synced ~= 0 or closed ~= 0 then return false, "short write to " .. path end
	return true
end

--- Replaces a file whole: a reader or a crash sees the old text or the new one.
--- @param path string
--- @param text string
--- @return boolean|nil ok, string|nil reason
function M.replace(path, text)
	local temporary = path .. ".tmp"
	os.remove(temporary)
	local created, reason = M.create(temporary, text)
	if not created then
		os.remove(temporary)
		return nil, reason
	end
	local renamed, rename_reason = os.rename(temporary, path)
	if not renamed then
		os.remove(temporary)
		return nil, tostring(rename_reason)
	end
	-- The rename itself is durable only once the folder is. Some network file
	-- systems refuse to sync a folder; the new text is already in place then.
	local C = libc()
	local folder = C.ergopti_private_file_open(NativePath.dirname(path) or ".", O_RDONLY, PRIVATE_MODE)
	if folder >= 0 then
		C.ergopti_private_file_fsync(folder)
		C.ergopti_private_file_close(folder)
	end
	return true
end

return M
