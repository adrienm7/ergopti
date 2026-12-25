--- core/fs/adapters/file_system.lua

--- ==============================================================================
--- MODULE: FileSystem Adapter (Linux)
--- DESCRIPTION:
--- Linux implementation of the FileSystem port contract defined in
--- apps/ergoptia/src/_shared/core/ports/FileSystem.spec.js. Wraps Lua's standard
--- io.open behind the five canonical methods (read, write, append, exists,
--- delete) so domain modules perform file I/O without coupling to OS APIs.
---
--- FEATURES & RATIONALE:
--- 1. UTF-8 everywhere: all reads and writes use the "r"/"w"/"a" modes which
---    pass raw bytes through. LuaJIT on Linux runs in a UTF-8 locale by default
---    so string content is already UTF-8.
--- 2. Fail-safe returns: read() returns nil on any error; write/append/delete
---    return false. No exceptions propagate to the caller.
--- 3. Defensive pcall: every io.open call is wrapped in pcall because
---    permission errors and locked files can panic the Lua runtime.
--- 4. exists() uses metadata only: LuaFileSystem, libuv or native libc, then the
---    shell's test builtin on plain Lua. No readable stream is required.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "core.fs.adapters.file_system"
local ENOENT = 2 -- Native Linux errno: a failed unlink proves absence only here.

--- Rejects paths that a native C-string API would silently truncate.
--- @param path any
--- @return boolean
local function valid_native_path(path)
	return type(path) == "string" and path ~= "" and not path:find("\0", 1, true)
end

--- Reads exact bytes while distinguishing absence from a failed read.
--- @param path string Source path.
--- @return string|nil content
--- @return string status
--- @return string|nil detail
function M.read_with_status(path)
	return require("core.text.engine.toml_codec.writer").read_classified(path)
end

--- Publishes through the shared atomic writer after its exact source check.
--- This synchronous port completes before the daemon dispatches another callback.
--- @param path string Destination path.
--- @param content string Complete replacement bytes.
--- @param expected table Classified source precondition.
--- @return boolean committed
--- @return string|nil detail
function M.write_if_unchanged(path, content, expected)
	return require("core.text.engine.toml_codec.writer").publish_if_unchanged(path, content, nil, expected)
end

--- Publishes exact source bytes with a captured final logical admission.
--- @param path string Destination path.
--- @param content string Candidate bytes.
--- @param expected table Exact classified source.
--- @param admission function Final publication admission.
--- @return boolean committed
--- @return string|nil detail
function M.write_if_unchanged_admitted(path, content, expected, on_error, admission)
	if type(admission) ~= "function" then return false, "publication admission required" end
	return require("core.text.engine.toml_codec.writer").publish_if_unchanged(path, content, nil, expected, on_error, admission)
end

-- LuaFileSystem is optional — present on most LuaJIT installations.
-- TODO(linux): declare lfs in vendor/ so it is always available.
local ok_lfs, lfs = pcall(require, "lfs")
if not ok_lfs then lfs = nil end

local native_stat = lfs and type(lfs.attributes) == "function" and lfs.attributes or nil
if not native_stat then
	local ok_uv, uv = pcall(require, "luv")
	if ok_uv and type(uv) == "table" and type(uv.fs_stat) == "function" then native_stat = uv.fs_stat end
end

-- LuaJIT always has FFI, even when its optional C-module path omits luv/lfs.
--- Classifies a selected path without following its final symlink. Only a
--- native ENOENT is evidence for trying a punctuation-stripped alternative.
--- @param path string Literal selected path.
--- @return string status `present`, `absent`, or `error`.
function M.path_status(path)
	if not valid_native_path(path) then return "error" end
	local ok_uv, uv = pcall(require, "luv")
	if ok_uv and type(uv) == "table" and type(uv.fs_lstat) == "function" then
		local called, attributes, _, code = pcall(uv.fs_lstat, path)
		if not called then return "error" end
		if type(attributes) == "table" then return "present" end
		return code == "ENOENT" and "absent" or "error"
	end
	if lfs and type(lfs.symlinkattributes) == "function" then
		local called, attributes, _, errno = pcall(lfs.symlinkattributes, path)
		if not called then return "error" end
		if type(attributes) == "table" then return "present" end
		return errno == ENOENT and "absent" or "error"
	end
	return "error"
end

-- Keep daemon reload metadata in-process on that normal runtime as well.
local native_exists
if not native_stat then
	local ok_ffi, ffi = pcall(require, "ffi")
	if ok_ffi and type(ffi) == "table" and pcall(ffi.cdef, "int faccessat(int fd, const char *path, int mode, int flags);") then
		local ok_symbol, call = pcall(function() return ffi.C.faccessat end)
		if ok_symbol then
			local AT_FDCWD, F_OK, AT_EACCESS = -100, 0, 512 -- Linux libc ABI.
			native_exists = function(path) return call(AT_FDCWD, path, F_OK, AT_EACCESS) == 0 end
		end
	end
end


-- ========================================
-- ========================================
-- ======= 1/ Adapter Methods =============
-- ========================================
-- ========================================

--- Reads the entire contents of a regular file as a string.
--- Native descriptor admission rejects FIFO/socket sources before stdio can wait.
--- @param path string Absolute path to the file.
--- @return string|nil File contents, or nil on any error.
function M.read(path)
	if not valid_native_path(path) then
		Logger.error(LOG, "read(): path must be a non-empty string without NUL.")
		return nil
	end

	local ok, result = pcall(function()
		local fh, err = require("core.fs.engine.regular_file_reader").open(path)
		if not fh then
			Logger.debug(LOG, "read(): cannot open '%s' — %s", path, tostring(err))
			return nil
		end
		-- A read exception still leaves an owned stream to close. Publish bytes
		-- only after both operations returned successful native receipts.
		local read_ok, content, read_err = pcall(fh.read, fh, "*a")
		local close_ok, closed, close_err = pcall(fh.close, fh)
		if not read_ok or type(content) ~= "string" then
			Logger.error(LOG, "read(): native read failed for '%s' — %s", path,
				tostring(read_ok and read_err or content))
			return nil
		end
		if not close_ok or closed ~= true then
			Logger.error(LOG, "read(): native close failed for '%s' — %s", path,
				tostring(close_ok and close_err or closed))
			return nil
		end
		return content
	end)

	if not ok then
		Logger.error(LOG, "read(): unexpected error on '%s' — %s", path, tostring(result))
		return nil
	end
	return result
end

--- Reads at most max_bytes from a regular file, refusing a longer one before
--- its remaining bytes are read (the macOS adapter's read_bounded contract).
--- @param path string Absolute path to the file.
--- @param max_bytes integer Maximum accepted byte length.
--- @return string|nil content
--- @return string status `ok`, `absent`, `too_large`, or `error`.
--- @return string|nil detail
function M.read_bounded(path, max_bytes)
	if type(max_bytes) ~= "number" or max_bytes < 0 or max_bytes % 1 ~= 0 then
		return nil, "error", "max_bytes must be a non-negative integer"
	end
	if not valid_native_path(path) then return nil, "error", "path must be a non-empty string without NUL" end
	local status = M.path_status(path)
	if status == "absent" then return nil, "absent", nil end
	local fh, open_err = require("core.fs.engine.regular_file_reader").open(path)
	if not fh then return nil, "error", tostring(open_err) end
	local read_ok, content, read_err = pcall(fh.read, fh, max_bytes + 1)
	local close_ok, closed, close_err = pcall(fh.close, fh)
	if not read_ok or (content ~= nil and type(content) ~= "string") then
		return nil, "error", tostring(read_ok and read_err or content)
	end
	if not close_ok or closed ~= true then return nil, "error", tostring(close_ok and close_err or closed) end
	-- read(n) answers nil alone at the end of an empty file, and nil with a
	-- reason when the kernel refused the read.
	if content == nil and read_err ~= nil then return nil, "error", tostring(read_err) end
	content = content or ""
	if #content > max_bytes then return nil, "too_large", nil end
	return content, "ok", nil
end

--- Writes and closes a native file, preserving both failure receipts.
--- A successful write alone does not guarantee that buffered bytes were flushed.
--- LuaJIT can return true from write; stock Lua returns the file handle instead.
--- @param fh userdata Open native file.
--- @param content string Bytes to write.
--- @param path string Destination for diagnostics.
--- @param operation string Adapter operation.
--- @return boolean
local function write_and_close(fh, content, path, operation)
	local write_ok, written, write_err = pcall(fh.write, fh, content)
	local close_ok, closed, close_err = pcall(fh.close, fh)
	if not write_ok or not written then
		Logger.error(LOG, "%s(): write failed for '%s' — %s", operation, path,
			tostring(write_ok and write_err or written))
		return false
	end
	if not close_ok or not closed then
		Logger.error(LOG, "%s(): close failed for '%s' — %s", operation, path,
			tostring(close_ok and close_err or closed))
		return false
	end
	return true
end

--- Creates a new file exclusively and confirms its full contents.
--- @param path string Native destination.
--- @param content string Bytes to publish.
--- @return boolean written
--- @return string|number|nil reason Native open refusal (including EEXIST).
function M.write_new(path, content)
	if not valid_native_path(path) or type(content) ~= "string" then return false, "invalid" end
	-- A different writer can change the same inode after our exclusive create.
	-- Leave partial output on failure: inode identity cannot authorize unlinking
	-- another writer's subsequent bytes.
	local stream, detail, code, _, current, same_owned, release_pin = require("core.fs.engine.regular_file_writer").open(path, "wx", true)
	if not stream then return false, code or detail end
	if type(release_pin) ~= "function" then pcall(stream.close, stream); return false, "descriptor ownership unavailable" end
	local wrote, accepted = pcall(stream.write, stream, content)
	local closed, acknowledged = pcall(stream.close, stream)
	if not wrote or not accepted or not closed or acknowledged ~= true then
		local released, pin_closed = pcall(release_pin)
		if not released or pin_closed ~= true then return false, "descriptor close unconfirmed" end
		return false, "write refused"
	end
	local owned, original = pcall(same_owned)
	local checked, same = pcall(current, content)
	local rechecked, still_original = pcall(same_owned)
	local released, pin_closed = pcall(release_pin)
	if not released or pin_closed ~= true then return false, "descriptor close unconfirmed" end
	if not owned or original ~= true or not checked or same ~= true or not rechecked or still_original ~= true then
		return false, "file changed"
	end
	return true
end

--- Writes content to a file, overwriting any existing content.
--- Admits a pinned regular destination before truncation; FIFOs cannot block.
--- @param path    string Absolute path to the file.
--- @param content string UTF-8 content to write.
--- @return boolean true on success, false on any error.
function M.write(path, content)
	if not valid_native_path(path) then
		Logger.error(LOG, "write(): path must be a non-empty string without NUL.")
		return false
	end
	if type(content) ~= "string" then
		Logger.error(LOG, "write(): content must be a string.")
		return false
	end

	local ok, result = pcall(function()
		local fh, err = require("core.fs.engine.regular_file_writer").open(path, "w")
		if not fh then
			Logger.error(LOG, "write(): cannot open '%s' for writing — %s", path, tostring(err))
			return false
		end
		return write_and_close(fh, content, path, "write")
	end)

	if not ok then
		Logger.error(LOG, "write(): unexpected error on '%s' — %s", path, tostring(result))
		return false
	end
	return result == true
end

--- Appends content to a file, creating it if it does not exist.
--- Admits a pinned regular destination before any buffered write.
--- @param path    string Absolute path to the file.
--- @param content string UTF-8 content to append.
--- @return boolean true on success, false on any error.
function M.append(path, content)
	if not valid_native_path(path) then
		Logger.error(LOG, "append(): path must be a non-empty string without NUL.")
		return false
	end
	if type(content) ~= "string" then
		Logger.error(LOG, "append(): content must be a string.")
		return false
	end

	local ok, result = pcall(function()
		local fh, err = require("core.fs.engine.regular_file_writer").open(path, "a")
		if not fh then
			Logger.error(LOG, "append(): cannot open '%s' for appending — %s", path, tostring(err))
			return false
		end
		return write_and_close(fh, content, path, "append")
	end)

	if not ok then
		Logger.error(LOG, "append(): unexpected error on '%s' — %s", path, tostring(result))
		return false
	end
	return result == true
end

--- Returns true if a file or directory exists at the given path.
--- @param path string Absolute path to test.
--- @return boolean true if the path exists, false otherwise.
function M.exists(path)
	if not valid_native_path(path) then return false end

	-- Metadata does not need read permission and never waits on a FIFO/socket.
	if native_stat then
		local ok, attrs = pcall(native_stat, path)
		return ok and attrs ~= nil
	end
	if native_exists then
		local ok, present = pcall(native_exists, path)
		return ok and present == true
	end

	-- Minimal Lua installations still have the POSIX shell's metadata builtin.
	-- Opening the path here mistook unreadability for absence and blocked FIFOs.
	local ok, present = pcall(function()
		local Shell = require("core.process.adapters.shell_runner")
		return Shell.run("test -e " .. Shell.quote(path) .. " 2>/dev/null")
	end)
	return ok and present == true
end

--- Names what a path is, following symlinks as `test -f` and `test -d` do,
--- from the file metadata alone: no shell, no open, no wait on a FIFO.
--- @param path string Absolute path to classify.
--- @return string|nil kind "file", "dir" or "other"; nil when nothing is there.
function M.path_kind(path)
	if not valid_native_path(path) then return nil end
	if not native_stat then error("file_system.path_kind: neither lfs nor luv can read file metadata", 2) end
	local ok, attrs = pcall(native_stat, path)
	if not ok or type(attrs) ~= "table" then return nil end
	local kind = attrs.type or attrs.mode
	if kind == "file" then return "file" end
	if kind == "directory" then return "dir" end
	return "other"
end

--- Deletes a file. Returns true if the file was deleted or was already absent.
--- @param path string Absolute path to the file to delete.
--- @return boolean true on success or file-not-found, false on any other error.
function M.delete(path)
	if not valid_native_path(path) then
		Logger.error(LOG, "delete(): path must be a non-empty string without NUL.")
		return false
	end

	-- A stat/open refusal is ambiguous and follows symlinks. Delete the path
	-- itself and classify the native receipt instead of racing an existence probe.
	local ok, removed, detail, errno = pcall(os.remove, path)
	if ok and (removed == true or errno == ENOENT) then return true end
	Logger.error(LOG, "delete(): os.remove failed for '%s' — %s", path,
		tostring(ok and detail or removed))
	return false
end


-- Preserve the actual constructor's methods, including absent capabilities.
-- This pure identity receipt neither invokes IO nor grants config readiness.
local configuration_reader, configuration_writer, configuration_publisher =
	rawget(M, "read_with_status"), rawget(M, "write_if_unchanged"), rawget(M, "write_if_unchanged_admitted")
local configuration_remover, configuration_admitted_remover, configuration_exact_remover, configuration_delete =
	rawget(M, "remove_if_unchanged"), rawget(M, "remove_if_unchanged_admitted"), rawget(M, "remove_exact"), rawget(M, "delete")

--- Returns this initializer's actual native method identities without IO.
--- Public export replacement cannot change these captured values. Consumers
--- still own loader-origin, raw live-export and source/publication admission.
--- @return table owner
--- @return function reader
--- @return function writer
--- @return function publisher
--- @return function|nil remover
--- @return function|nil admitted_remover
--- @return function|nil exact_remover
--- @return function delete
function M.configuration_ports()
	return M, configuration_reader, configuration_writer, configuration_publisher,
		configuration_remover, configuration_admitted_remover, configuration_exact_remover, configuration_delete
end

-- The owner is checked against the shared spec when it loads: a missing method
-- or a half-offered capability would otherwise fail late, inside a publication.
require("core.fs.engine.ports").check_owner(M)

return M
