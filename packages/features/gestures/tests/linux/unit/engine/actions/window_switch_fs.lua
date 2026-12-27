--- tests/unit/gestures/engine/actions/window_switch_fs.lua

--- ==============================================================================
--- MODULE: Window Switch Stand-in File System
--- DESCRIPTION:
--- The private transport folder the window switch and its worker share, in
--- memory: inodes, held descriptors and the native calls made on them, each of
--- which a case can replace to refuse, raise or swap a file.
--- ==============================================================================

local M = {}

local Constants = require("luv").constants

local function stat(node)
	if not node then return nil end
	return { type = node.type, dev = node.dev, ino = node.ino, mode = node.mode,
		size = node.size or #node.bytes }
end

--- The calls that create, open and inspect.
local function add_reading(fs, real)
	function real.fs_mkdtemp(template)
		local path = template:gsub("XXXXXX", "000001")
		fs.put(path, "directory")
		return path
	end
	function real.fs_open(path, flags, mode)
		fs.opens[#fs.opens + 1] = { path = path, flags = flags, mode = mode }
		if flags == "wx" then
			if fs.nodes[path] then return nil end
			fs.put(path, "file")
		end
		local node = fs.nodes[path]
		if not node then return nil end
		fs.next_fd = fs.next_fd + 1
		fs.fds[fs.next_fd] = node
		return fs.next_fd
	end
	function real.fs_fstat(fd) return stat(fs.fds[fd]) end
	function real.fs_lstat(path) return stat(fs.nodes[path]) end
	function real.fs_read(fd, size, offset) return fs.fds[fd].bytes:sub(offset + 1, offset + size) end
end

--- The calls that change or remove.
local function add_changing(fs, real)
	function real.fs_write(fd, data, offset)
		local node = fs.fds[fd]
		node.bytes = node.bytes:sub(1, offset) .. data .. node.bytes:sub(offset + #data + 1)
		return #data
	end
	function real.fs_ftruncate(fd, size)
		fs.fds[fd].bytes = fs.fds[fd].bytes:sub(1, size)
		return true
	end
	function real.fs_close(fd)
		if not fs.fds[fd] then return nil end
		fs.fds[fd] = nil
		return true
	end
	function real.fs_unlink(path)
		if not fs.nodes[path] then return nil end
		fs.nodes[path] = nil
		return true
	end
	function real.fs_rmdir(path)
		for other in pairs(fs.nodes) do
			if other ~= path and other:sub(1, #path + 1) == path .. "/" then return nil end
		end
		if not fs.nodes[path] then return nil end
		fs.nodes[path] = nil
		return true
	end
end

--- The default answers of every native call over one file system.
local function stand_ins(fs)
	local real = {}
	add_reading(fs, real)
	add_changing(fs, real)
	return real
end

--- Builds an empty file system.
--- @return table fs `native` holds the calls, `nodes` the paths, `hooks` the overrides.
function M.new()
	local fs = { nodes = {}, hooks = {}, fds = {}, calls = {}, opens = {}, next_ino = 100, next_fd = 0 }

	--- Puts a fresh inode at a path.
	function fs.put(path, kind, bytes, mode)
		fs.next_ino = fs.next_ino + 1
		local node = { type = kind or "file", dev = 1, ino = fs.next_ino, bytes = bytes or "",
			mode = mode or (kind == "directory" and 16832 or 33152) }
		fs.nodes[path] = node
		return node
	end

	local real = stand_ins(fs)

	fs.native = { constants = Constants }
	for name, call in pairs(real) do
		fs.native[name] = function(...)
			fs.calls[#fs.calls + 1] = name
			if fs.hooks[name] then return fs.hooks[name](call, ...) end
			return call(...)
		end
	end

	--- @return number Descriptors opened and not yet closed.
	function fs.held()
		local count = 0
		for _ in pairs(fs.fds) do count = count + 1 end
		return count
	end

	--- @return number Times a native call was made.
	function fs.count(name)
		local count = 0
		for _, called in ipairs(fs.calls) do if called == name then count = count + 1 end end
		return count
	end

	return fs
end

return M
